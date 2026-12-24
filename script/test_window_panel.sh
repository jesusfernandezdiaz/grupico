#!/usr/bin/env bash
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCOPE="${1:-all}"
case "$SCOPE" in
  all|--display-loop-only|--inline-rename-only|--space-visibility-only) ;;
  *) echo "Usage: $0 [--display-loop-only|--inline-rename-only|--space-visibility-only]" >&2; exit 2 ;;
esac
BUNDLE="$ROOT_DIR/build/tests/WindowPanelChecks.app"
RESULT="$ROOT_DIR/build/tests/panel-result.txt"
mkdir -p "$BUNDLE/Contents/MacOS" "$ROOT_DIR/build/ModuleCache"
xcrun swiftc -module-cache-path "$ROOT_DIR/build/ModuleCache" \
  "$ROOT_DIR/grupico/grupico/Support/WindowOrder.swift" \
  "$ROOT_DIR/grupico/grupico/Support/WindowGeometry.swift" \
  "$ROOT_DIR/grupico/grupico/Support/FrameUpdateLoop.swift" \
  "$ROOT_DIR/grupico/grupico/Services/WindowSpaces.swift" \
  "$ROOT_DIR/grupico/grupico/Services/VentanicaPanel.swift" \
  "$ROOT_DIR/grupico/grupico/Services/TabNameEditor.swift" \
  "$ROOT_DIR/grupico/grupico/Views/HeaderDragRegion.swift" \
  "$ROOT_DIR/grupico/grupico/Views/WindowFrameSurface.swift" \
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
/usr/bin/open -W -n "$BUNDLE" --args "$RESULT" "$SCOPE"
cat "$RESULT"
[[ "$(cat "$RESULT")" == PASS:* ]]
