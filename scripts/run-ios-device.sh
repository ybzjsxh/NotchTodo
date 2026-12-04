#!/bin/zsh
set -euo pipefail
# Build the iOS app and install it on a connected iPhone or iPad.
# Usage: ./scripts/run-ios-device.sh [device name or UDID]
# With no argument, uses the only connected device, otherwise prints the connected list.
cd -- "$(dirname -- "$0")/.."
# Refresh Config/Local.xcconfig from the uncommitted .env.
python3 scripts/local_config.py write --quiet

derived_data="build/ios-device"
log_path="build/ios-device-run.log"
device_name="${1:-}"

# Pick the physical device: an explicit name or UDID, or the single connected one.
resolution=$(python3 - "$device_name" <<'PY'
import json, re, subprocess, sys, tempfile

requested = sys.argv[1]
path = tempfile.mktemp(suffix=".json")
try:
    subprocess.run(
        ["xcrun", "devicectl", "list", "devices", "--json-output", path, "--quiet"],
        check=True, capture_output=True, text=True,
    )
    devices = json.load(open(path))["result"]["devices"]
except Exception as error:
    sys.exit(f"Could not list devices: {error}")

physical = [
    device for device in devices
    if device.get("hardwareProperties", {}).get("platform") == "iOS"
]
connected = [
    device for device in physical
    if device.get("connectionProperties", {}).get("tunnelState") == "connected"
]

def name(device):
    return device.get("deviceProperties", {}).get("name", "Unknown")

def udid_of(device):
    return device.get("hardwareProperties", {}).get("udid", "")

def state_of(device):
    connection = device.get("connectionProperties", {})
    return connection.get("tunnelState", "unknown"), connection.get("transportType", "unknown")

def describe(device):
    state, transport = state_of(device)
    return f"{name(device)} ({device['identifier']}, {'connected' if device in connected else state + ' over ' + transport})"

probed = {}

def is_reachable(device):
    # `devicectl list devices` can keep reporting "disconnected" after the pairing
    # tunnel is already up, so confirm with one real connection attempt.
    if device.get("connectionProperties", {}).get("tunnelState") == "connected":
        return True
    key = device["identifier"]
    if key not in probed:
        try:
            probed[key] = subprocess.run(
                ["xcrun", "devicectl", "device", "info", "details", "--device", key],
                capture_output=True, text=True, timeout=25,
            ).returncode == 0
        except Exception:
            probed[key] = False
    return probed[key]

def candidates(requested):
    # Accept a name, a partial name, the listing's "Name (Identifier)" line, either
    # identifier (devicectl UUID or hardware UDID), and ignore surrounding quotes.
    key = requested.strip().strip("'\"").lower()
    tokens = {key}
    head, _, tail = key.partition("(")
    if tail:
        tokens |= {head.strip(), tail.strip().rstrip(")").strip()}
    else:
        tokens.add(key)
    return tokens

def matches_requested(device):
    keys = {
        name(device).lower(),
        device["identifier"].lower(),
        udid_of(device).lower(),
    }
    tokens = candidates(requested)
    return any(token in keys for token in tokens if token) or any(
        token and token in name(device).lower() for token in tokens
    )

if requested:
    matches = [device for device in physical if matches_requested(device)]
    if not matches:
        available = ", ".join(describe(d) for d in physical) or "none"
        sys.exit(f"No device matching {requested!r}. Available: {available}")
    if len(matches) > 1:
        connected_matches = [device for device in matches if is_reachable(device)]
        if len(connected_matches) != 1:
            listing = ", ".join(f"{name(d)} ({d['identifier']})" for d in matches)
            sys.exit(f"Several devices match {requested!r}: {listing}. Pass a full UDID.")
        matches = connected_matches
    target = matches[0]
elif len(connected) == 1:
    target = connected[0]
elif not connected:
    if len(physical) == 1 and is_reachable(physical[0]):
        target = physical[0]
    elif physical:
        listing = ", ".join(describe(d) for d in physical)
        sys.exit(f"No connected iPhone or iPad. Known devices: {listing}. Connect over USB, unlock, and trust this Mac.")
    else:
        sys.exit("No connected iPhone or iPad. Unlock the device, trust this Mac, and enable Developer Mode.")
else:
    listing = ", ".join(f"{name(d)} ({d['identifier']})" for d in connected)
    sys.exit(f"Several devices are connected: {listing}. Pass a name or UDID.")

if target not in connected and not is_reachable(target):
    state, transport = state_of(target)
    sys.exit(
        f"{name(target)} is not connected (tunnel: {state}, transport: {transport}). "
        "Connect it over USB, unlock it, and trust this Mac, then try again."
    )

# devicectl identifies devices by its own UUID; xcodebuild and the install commands
# want the hardware UDID, which devicectl reports as hardwareProperties.udid.
udid = udid_of(target) or None
if not udid:
    # Older devicectl builds omit that field, so fall back to xctrace's listing.
    try:
        listing = subprocess.run(
            ["xcrun", "xctrace", "list", "devices"],
            check=True, capture_output=True, text=True,
        ).stdout
    except Exception as error:
        sys.exit(f"Could not read device UDIDs: {error}")

    for line in listing.split("== Simulators ==")[0].splitlines():
        match = re.match(r"^\s*(.*) \(([^()]+)\) \(([0-9A-Fa-f-]+)\)\s*$", line)
        if match and match.group(1) == name(target):
            udid = match.group(3)
            break
if not udid:
    sys.exit(f"Found {name(target)} but not its UDID. Reconnect the device and unlock it.")

print(udid, name(target))
PY
)
udid=${resolution%% *}
device_label=${resolution#* }

build_args=(
  -project NotchTodo.xcodeproj
  -scheme NotchTodo-iOS
  -configuration Debug
  -destination "platform=iOS,id=$udid"
  -derivedDataPath "$derived_data"
)
# Opt into CloudKit signing when the team has registered the shared container.
if [[ "${NOTCHTODO_ICLOUD:-0}" == 1 ]]; then
  build_args+=(NOTCHTODO_CLOUD_ENTITLEMENTS=Config/NotchTodo.entitlements)
fi
# Reuse the checked-out Swift packages when present so builds work offline.
# The simulator script already has them, so share that cache for a first device build.
for packages in "$derived_data/SourcePackages" build/ios/SourcePackages; do
  if [[ -d "$packages/checkouts" ]]; then
    build_args+=(
      -clonedSourcePackagesDirPath "$packages"
      -onlyUsePackageVersionsFromResolvedFile
      -disableAutomaticPackageResolution
    )
    break
  fi
done

mkdir -p build
echo "Building NotchTodo-iOS for $device_label…"
# Automatic signing refreshes the profile and registers new devices when needed.
if ! xcodebuild "${build_args[@]}" -allowProvisioningUpdates build > "$log_path" 2>&1; then
  grep -E "error:|BUILD FAILED" "$log_path" | tail -20 || true
  echo "Build failed. Full log: $log_path"
  exit 1
fi
grep -E "warning: .*(signing|provisioning)" "$log_path" || true

app="$derived_data/Build/Products/Debug-iphoneos/NotchTodo-iOS.app"
[[ -d "$app" ]] || { echo "Missing build product: $app"; exit 1; }
bundle_id=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$app/Info.plist")
version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Info.plist")
build_number=$(/usr/libexec/PlistBuddy -c 'Print CFBundleVersion' "$app/Info.plist")

echo "Installing $bundle_id on $device_label…"
xcrun devicectl device install app --device "$udid" "$app"
# Replace an already running copy so the new build is what shows up.
xcrun devicectl device process launch --terminate-existing --device "$udid" "$bundle_id"

printf 'Running %s (%s, build %s) on %s (%s)\n' "$bundle_id" "$version" "$build_number" "$device_label" "$udid"
printf 'App: %s\nLog: %s\n' "$app" "$log_path"
