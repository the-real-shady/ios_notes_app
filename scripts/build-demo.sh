#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
unset OPENROUTER_API_KEY

mode=${1:-sim}
options=(-hideShellScriptEnvironment)
case "$mode" in
  sim) sdk=iphonesimulator; destination="generic/platform=iOS Simulator" ;;
  phone)
    sdk=iphoneos
    destination="generic/platform=iOS"
    options+=("DEVELOPMENT_TEAM=${DEVELOPMENT_TEAM:?Set DEVELOPMENT_TEAM}" -allowProvisioningUpdates)
    ;;
  *) echo "Usage: $0 [sim|phone]" >&2; exit 2 ;;
esac
out="$PWD/.build/demo/$mode"
mkdir -p "$out"
stage=$(mktemp -d "$out/stage.XXXXXX")
trap 'python3 -c "import shutil,sys; shutil.rmtree(sys.argv[1])" "$stage"' EXIT
derived=${DERIVED_DATA:-"$PWD/.build/demo/DerivedData"}
if [[ -n ${SWIFT_PACKAGES:-} ]]; then
  options+=(-clonedSourcePackagesDirPath "$SWIFT_PACKAGES" -skipPackageUpdates)
fi
xcodebuild -quiet -project Konspekt.xcodeproj -scheme Konspekt -configuration Release \
  -destination "$destination" \
  -derivedDataPath "$derived" -scmProvider system "${options[@]}" \
  PRODUCT_BUNDLE_IDENTIFIER=online.nandt.konspekt.demo \
  KONSPEKT_DEMO=DEMO build

app="$stage/Payload/Konspekt.app"
mkdir -p "$stage/Payload"
ditto "$derived/Build/Products/Release-$sdk/Konspekt.app" "$app"
ditto Demo "$app/Demo"
plutil -replace CFBundleDisplayName -string 'Конспект Демо' "$app/Info.plist"
identity=-
if [[ $mode == phone ]]; then
  codesign -d --extract-certificates="$stage/cert" "$app"
  identity=$(shasum -a 1 "$stage/cert0" | cut -d' ' -f1)
fi
codesign --force --sign "$identity" --preserve-metadata=entitlements,flags "$app"
codesign --verify --deep --strict "$app"
if [[ $mode == phone ]]; then
  ditto --norsrc -c -k --keepParent "$stage/Payload" "$stage/Konspekt-Demo.ipa"
  mv "$stage/Konspekt-Demo.ipa" "$out/"
else
  ditto --norsrc -c -k --keepParent "$app" "$stage/Konspekt-Simulator.zip"
  mv "$stage/Konspekt-Simulator.zip" "$out/"
fi
echo "$out"
