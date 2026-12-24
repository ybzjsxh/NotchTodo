#!/bin/zsh
set -euo pipefail
# Build the iOS app and run it on a Simulator. Usage: ./scripts/run-ios.sh [device name or UDID]
# With no argument, reuses the booted simulator, otherwise boots the first available iPhone.
cd -- "$(dirname -- "$0")/.."
# Refresh Config/Local.xcconfig from the uncommitted .env.
python3 scripts/local_config.py write --quiet

derived_data="build/ios"
log_path="build/ios-run.log"
device_name="${1:-}"

# A booted device is always reused; an explicit name or UDID can pick another one.
resolution=$(python3 - "$device_name" <<'PY'
import json, subprocess, sys

requested = sys.argv[1]
data = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "-j"], text=True))["devices"]
devices = [device for devices in data.values() for device in devices]
booted = [device for device in devices if device.get("state") == "Booted"]

def pick(match):
    for device in match:
        if device.get("state") == "Booted":
            return device
    return match[0]

if requested:
    matches = [device for device in devices if requested in (device["name"], device["udid"])]
    if not matches:
        sys.exit(f"No available simulator named {requested!r}; run: xcrun simctl list devices available")
    target = pick(matches)
elif booted:
    target = pick([device for device in booted if device["name"].startswith("iPhone")] or booted)
else:
    iphones = [device for device in devices if device["name"].startswith("iPhone")]
    if not iphones:
        sys.exit("No available iPhone simulator; install an iOS runtime in Xcode")
    target = iphones[0]

print(target["udid"], target["state"].lower())
PY
)
udid=${resolution%% *}
state=${resolution##* }

if [[ "$state" != "booted" ]]; then
  echo "Booting simulator $udid…"
  xcrun simctl boot "$udid"
fi
open -a Simulator
xcrun simctl bootstatus "$udid" -b

build_args=(
  -project NotchTodo.xcodeproj
  -scheme NotchTodo-iOS
  -configuration Debug
  -sdk iphonesimulator
  -destination "platform=iOS Simulator,id=$udid,arch=$(uname -m)"
  -derivedDataPath "$derived_data"
)
# Reuse the checked-out Swift packages when present so builds work offline.
if [[ -d "$derived_data/SourcePackages/checkouts" ]]; then
  build_args+=(
    -clonedSourcePackagesDirPath "$derived_data/SourcePackages"
    -onlyUsePackageVersionsFromResolvedFile
    -disableAutomaticPackageResolution
  )
fi

mkdir -p build
# Serialize builds sharing build/ios so concurrent xcodebuild runs don't lock build.db.
exec 9>build/ios-build.lock
if ! python3 -c 'import fcntl; fcntl.flock(9, fcntl.LOCK_EX | fcntl.LOCK_NB)' 2>/dev/null; then
  echo "Another iOS build is already using build/ios; waiting for it to finish…"
  python3 -c 'import fcntl; fcntl.flock(9, fcntl.LOCK_EX)'
fi
echo "Building NotchTodo-iOS for simulator $udid…"
xcodebuild "${build_args[@]}" -quiet build 2>&1 | tee "$log_path"

app="$derived_data/Build/Products/Debug-iphonesimulator/NotchTodo-iOS.app"
[[ -d "$app" ]] || { echo "Missing build product: $app"; exit 1; }
bundle_id=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$app/Info.plist")
version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Info.plist")
build_number=$(/usr/libexec/PlistBuddy -c 'Print CFBundleVersion' "$app/Info.plist")

xcrun simctl install "$udid" "$app"
# Relaunch replaces an already running copy so the new build is what shows up.
xcrun simctl terminate "$udid" "$bundle_id" >/dev/null 2>&1 || true
xcrun simctl launch "$udid" "$bundle_id"
open -a Simulator

printf 'Running %s (%s, build %s) on simulator %s\n' "$bundle_id" "$version" "$build_number" "$udid"
printf 'App: %s\nLog: %s\n' "$app" "$log_path"
