#!/bin/bash
set -euo pipefail
TASK_SOURCE_DIR="$(cd "$(dirname "$0")" && pwd)"
TASK_ROOT="$(cd "$TASK_SOURCE_DIR/.." && pwd)"
TASK_VERSION="$(cat "$TASK_ROOT/VERSION")"
TASK_OUTPUT="$TASK_ROOT/build/release-$TASK_VERSION"
TASK_APP="$TASK_OUTPUT/CherryMac.app"
mkdir -p "$TASK_OUTPUT"
if [[ -e "$TASK_APP" ]]; then echo "Output already exists: $TASK_APP" >&2; exit 1; fi
TASK_STAGE="$(mktemp -d "$TASK_OUTPUT/.build.XXXXXX")"
trap 'rm -rf "$TASK_STAGE"' EXIT
mkdir -p "$TASK_STAGE/CherryMac.app/Contents/MacOS" "$TASK_STAGE/CherryMac.app/Contents/Resources"
TASK_SOURCES=()
for TASK_NAME in main InputRouter CherryHardware HostTextHandshake KeyboardPowerCycle KeymapWrite CherryMacro HardwareProfile WindowsProfile LightingModel HardwareWindow HardwareWorkspace HardwareLighting HardwareKeyRetention HardwareExtendedBackup ExtendedHardwareBackup ExtendedHardwareBackupStore ExtendedHardwareCapture ExtendedHardwareReadFrames ExtendedCaptureJournal ExtendedHardwareUSB ExtendedUSBRegistryIdentity ReceiverUSBInventory ReceiverPairingReports ReceiverPairingSelection ReceiverPairingDiscovery ReceiverPairingDevices ReceiverPairingWindow CalculatorService MacroPhysicalStop; do
  TASK_SOURCES+=("$TASK_SOURCE_DIR/$TASK_NAME.swift")
done
for TASK_ARCH in arm64 x86_64; do
  xcrun swiftc -D CHERRY_V1 -D CHERRY_MACRO_PRODUCT -D CHERRY_LIGHTING_PRODUCT "${TASK_SOURCES[@]}" -o "$TASK_STAGE/CherryMac-$TASK_ARCH" -framework Cocoa -framework IOKit -framework ApplicationServices -target "$TASK_ARCH-apple-macos13.0"
done
xcrun lipo -create "$TASK_STAGE/CherryMac-arm64" "$TASK_STAGE/CherryMac-x86_64" -output "$TASK_STAGE/CherryMac.app/Contents/MacOS/CherryMac"
cp "$TASK_SOURCE_DIR/Info.plist" "$TASK_STAGE/CherryMac.app/Contents/Info.plist"
cp "$TASK_ROOT/Assets/CherryMac.icns" "$TASK_STAGE/CherryMac.app/Contents/Resources/CherryMac.icns"
TASK_COMMIT="$(git -C "$TASK_ROOT" rev-parse HEAD)"
/usr/libexec/PlistBuddy -c "Add :CherryMacSourceCommit string $TASK_COMMIT" "$TASK_STAGE/CherryMac.app/Contents/Info.plist"
plutil -lint "$TASK_STAGE/CherryMac.app/Contents/Info.plist"
codesign --force --sign - -r='designated => identifier "local.cherrymac.adapter"' "$TASK_STAGE/CherryMac.app"
codesign --verify --deep --strict "$TASK_STAGE/CherryMac.app"
mv "$TASK_STAGE/CherryMac.app" "$TASK_APP"
ditto -c -k --sequesterRsrc --keepParent "$TASK_APP" "$TASK_OUTPUT/CherryMac-$TASK_VERSION-macOS.zip"
shasum -a 256 "$TASK_OUTPUT/CherryMac-$TASK_VERSION-macOS.zip"
echo "$TASK_APP"
