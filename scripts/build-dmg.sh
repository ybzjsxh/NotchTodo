#!/bin/zsh
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
# Refresh Config/Local.xcconfig from the uncommitted .env.
python3 scripts/local_config.py write --quiet

sign_identity=${NOTCHTODO_SIGN_IDENTITY:-}
notary_profile=${NOTCHTODO_NOTARY_PROFILE:-}
if [[ -n "$sign_identity" && -z "$notary_profile" ]] ||
   [[ -z "$sign_identity" && -n "$notary_profile" ]]; then
  print -u2 'Set both NOTCHTODO_SIGN_IDENTITY and NOTCHTODO_NOTARY_PROFILE for a notarized release.'
  exit 1
fi

release_version=$(python3 scripts/version.py show)
release_build=$(python3 scripts/version.py show --build)
xcodebuild -project NotchTodo.xcodeproj -scheme NotchTodo -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath build/mac \
  -onlyUsePackageVersionsFromResolvedFile \
  'ARCHS=arm64 x86_64' ONLY_ACTIVE_ARCH=NO CODE_SIGNING_ALLOWED=NO build

app_path=build/mac/Build/Products/Release/NotchTodo.app
plist_path="$app_path/Contents/Info.plist"
if [[ "$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$plist_path")" != "$release_version" ||
      "$(/usr/libexec/PlistBuddy -c 'Print CFBundleVersion' "$plist_path")" != "$release_build" ]]; then
  print -u2 'The built app version or build number does not match Config/Version.xcconfig.'
  exit 1
fi
lipo "$app_path/Contents/MacOS/NotchTodo" -verify_arch arm64 x86_64

output_dir="$PWD/build/dmg"
mkdir -p "$output_dir"
work_dir=$(mktemp -d "$output_dir/.package.XXXXXXXX")
trap 'rm -rf -- "$work_dir"' EXIT
stage_dir="$work_dir/stage"
staged_app="$stage_dir/NotchTodo.app"
mkdir "$stage_dir"
ditto "$app_path" "$staged_app"
ln -s /Applications "$stage_dir/Applications"

if [[ -n "$sign_identity" ]]; then
  codesign --force --sign "$sign_identity" --options runtime --timestamp "$staged_app"
else
  codesign --force --sign - "$staged_app"
fi
codesign --verify --deep --strict "$staged_app"

dmg_name="NotchTodo-${release_version}-macOS.dmg"
temporary_dmg="$work_dir/$dmg_name"
hdiutil create -volname NotchTodo -srcfolder "$stage_dir" -fs HFS+ -format UDZO "$temporary_dmg"

if [[ -n "$sign_identity" ]]; then
  bundle_id=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$plist_path")
  codesign --sign "$sign_identity" --timestamp --identifier "$bundle_id" "$temporary_dmg"
  xcrun notarytool submit "$temporary_dmg" --keychain-profile "$notary_profile" --wait
  xcrun stapler staple "$temporary_dmg"
  xcrun stapler validate "$temporary_dmg"
else
  print -u2 'This DMG uses ad hoc signing. macOS may block apps downloaded from it until the user approves them.'
fi

hdiutil verify "$temporary_dmg"
mv -f "$temporary_dmg" "$output_dir/$dmg_name"
printf 'Packaged %s (build %s)\n' "$output_dir/$dmg_name" "$release_build"
