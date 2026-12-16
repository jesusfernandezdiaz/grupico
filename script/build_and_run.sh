#!/usr/bin/env bash
set -euo pipefail
MODE="${1:-run}"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="grupico"
BUNDLE_ID="dev.ventanicas.mac"
APP_BUNDLE="$ROOT_DIR/build/Build/Products/Debug/$APP_NAME.app"
case "$MODE" in
  run|--debug|--logs|--telemetry|--verify|--build) ;;
  *) echo "Usage: $0 [--build|--debug|--logs|--telemetry|--verify]" >&2; exit 2 ;;
esac

app_is_running() {
  pgrep -x "$APP_NAME" >/dev/null || pgrep -x ventanicas >/dev/null
}

# Ask the app to quit normally so grouped windows are restored before rebuilding.
if [[ "$MODE" != "--build" ]] && app_is_running; then
  /usr/bin/osascript -e "tell application id \"$BUNDLE_ID\" to quit"
  for ((attempt=0; attempt<40; attempt++)); do
    if ! app_is_running; then break; fi
    sleep 0.1
  done
  if app_is_running; then
    echo "Grupico sigue restaurando ventanas. Cierra la app antes de volver a ejecutar." >&2
    exit 1
  fi
fi

xcodebuild -project "$ROOT_DIR/grupico/grupico.xcodeproj" -scheme grupico \
  -configuration Debug -destination 'platform=macOS' -derivedDataPath "$ROOT_DIR/build" \
  CODE_SIGN_IDENTITY=- build

case "$MODE" in
  --build) ;;
  --debug) lldb -- "$APP_BUNDLE/Contents/MacOS/$APP_NAME" ;;
  --logs|--telemetry)
    /usr/bin/open -n "$APP_BUNDLE"
    /usr/bin/log stream --info --style compact --predicate "process == \"$APP_NAME\""
    ;;
  --verify)
    /usr/bin/open -n "$APP_BUNDLE"
    sleep 1
    pgrep -x "$APP_NAME" >/dev/null
    echo "Grupico se ha abierto correctamente."
    ;;
  run) /usr/bin/open -n "$APP_BUNDLE" ;;
esac
