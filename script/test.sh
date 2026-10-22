#!/usr/bin/env bash
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
mkdir -p "$ROOT_DIR/build/tests" "$ROOT_DIR/build/ModuleCache"
xcrun swiftc -module-cache-path "$ROOT_DIR/build/ModuleCache" \
  "$ROOT_DIR/ventanicas/ventanicas/Support/WindowGeometry.swift" \
  "$ROOT_DIR/tests/WindowGeometryChecks.swift" \
  -o "$ROOT_DIR/build/tests/WindowGeometryChecks"
"$ROOT_DIR/build/tests/WindowGeometryChecks"
xcrun swiftc -module-cache-path "$ROOT_DIR/build/ModuleCache" \
  "$ROOT_DIR/ventanicas/ventanicas/Support/WindowStack.swift" \
  "$ROOT_DIR/tests/WindowStackChecks.swift" \
  -o "$ROOT_DIR/build/tests/WindowStackChecks"
"$ROOT_DIR/build/tests/WindowStackChecks"
xcrun swiftc -module-cache-path "$ROOT_DIR/build/ModuleCache" \
  "$ROOT_DIR/ventanicas/ventanicas/Support/TabStripLayout.swift" \
  "$ROOT_DIR/tests/TabStripLayoutChecks.swift" \
  -o "$ROOT_DIR/build/tests/TabStripLayoutChecks"
"$ROOT_DIR/build/tests/TabStripLayoutChecks"
xcrun swiftc -module-cache-path "$ROOT_DIR/build/ModuleCache" \
  "$ROOT_DIR/ventanicas/ventanicas/Support/WindowGeometry.swift" \
  "$ROOT_DIR/ventanicas/ventanicas/Support/WindowLayoutChanges.swift" \
  "$ROOT_DIR/ventanicas/ventanicas/Support/WindowOrder.swift" \
  "$ROOT_DIR/ventanicas/ventanicas/Services/LiveWindowSynchronizer.swift" \
  "$ROOT_DIR/tests/LiveSynchronizationChecks.swift" \
  -o "$ROOT_DIR/build/tests/LiveSynchronizationChecks"
"$ROOT_DIR/build/tests/LiveSynchronizationChecks"
