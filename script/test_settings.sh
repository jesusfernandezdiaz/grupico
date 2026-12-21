#!/usr/bin/env bash
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SOURCE_DIR="$ROOT_DIR/grupico/grupico"
BUNDLE="$ROOT_DIR/build/tests/SettingsChecks.app"
RESULT="$ROOT_DIR/build/tests/settings-result.txt"
mkdir -p "$BUNDLE/Contents/MacOS" "$ROOT_DIR/build/ModuleCache"
xcrun swiftc -module-cache-path "$ROOT_DIR/build/ModuleCache" \
  "$SOURCE_DIR"/Models/*.swift "$SOURCE_DIR"/Support/*.swift \
  "$SOURCE_DIR"/Services/*.swift "$SOURCE_DIR"/Stores/*.swift \
  "$SOURCE_DIR/App/LoginItem.swift" "$SOURCE_DIR/App/GrupicoSettings.swift" \
  "$SOURCE_DIR"/Views/*.swift \
  "$ROOT_DIR/tests/SettingsChecks.swift" \
  -o "$BUNDLE/Contents/MacOS/SettingsChecks"
cat > "$BUNDLE/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>SettingsChecks</string>
<key>CFBundleIdentifier</key><string>dev.ventanicas.settings-checks</string>
<key>CFBundleName</key><string>SettingsChecks</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
PLIST
printf 'PENDING' > "$RESULT"
/usr/bin/open -W -n --stdout "$ROOT_DIR/build/tests/settings-runtime.log" --stderr "$ROOT_DIR/build/tests/settings-runtime.log" "$BUNDLE" --args "$RESULT"
cat "$RESULT"
[[ "$(cat "$RESULT")" == PASS:* ]]
