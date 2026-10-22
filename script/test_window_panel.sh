#!/usr/bin/env bash
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUNDLE="$ROOT_DIR/build/tests/WindowPanelChecks.app"
RESULT="$ROOT_DIR/build/tests/panel-result.txt"
mkdir -p "$BUNDLE/Contents/MacOS" "$ROOT_DIR/build/ModuleCache"
xcrun swiftc -module-cache-path "$ROOT_DIR/build/ModuleCache" \
  "$ROOT_DIR/ventanicas/ventanicas/Support/WindowOrder.swift" \
  "$ROOT_DIR/ventanicas/ventanicas/Support/WindowGeometry.swift" \
  "$ROOT_DIR/ventanicas/ventanicas/Support/FrameUpdateLoop.swift" \
  "$ROOT_DIR/ventanicas/ventanicas/Services/VentanicaPanel.swift" \
  "$ROOT_DIR/ventanicas/ventanicas/Views/HeaderDragRegion.swift" \
  "$ROOT_DIR/ventanicas/ventanicas/Views/WindowFrameSurface.swift" \
  "$ROOT_DIR/tests/WindowPanelChecks.swift" \
  -o "$BUNDLE/Contents/MacOS/WindowPanelChecks"
cat > "$BUNDLE/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>WindowPanelChecks</string>
<key>CFBundleIdentifier</key><string>dev.ventanicas.panel-checks</string>
<key>CFBundleName</key><string>WindowPanelChecks</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
PLIST
printf 'PENDING' > "$RESULT"
/usr/bin/open -W -n "$BUNDLE" --args "$RESULT"
cat "$RESULT"
[[ "$(cat "$RESULT")" == PASS:* ]]
