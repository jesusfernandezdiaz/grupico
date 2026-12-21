#!/usr/bin/env bash
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
mkdir -p "$ROOT_DIR/build/tests" "$ROOT_DIR/build/ModuleCache"
xcrun swiftc -module-cache-path "$ROOT_DIR/build/ModuleCache" \
  "$ROOT_DIR/grupico/grupico/Support/WindowGeometry.swift" \
  "$ROOT_DIR/tests/WindowGeometryChecks.swift" \
  -o "$ROOT_DIR/build/tests/WindowGeometryChecks"
"$ROOT_DIR/build/tests/WindowGeometryChecks"
xcrun swiftc -module-cache-path "$ROOT_DIR/build/ModuleCache" \
  "$ROOT_DIR/grupico/grupico/Support/WindowRestoration.swift" \
  "$ROOT_DIR/tests/WindowRestorationChecks.swift" \
  -o "$ROOT_DIR/build/tests/WindowRestorationChecks"
"$ROOT_DIR/build/tests/WindowRestorationChecks"
xcrun swiftc -module-cache-path "$ROOT_DIR/build/ModuleCache" \
  "$ROOT_DIR/grupico/grupico/Support/WindowStack.swift" \
  "$ROOT_DIR/tests/WindowStackChecks.swift" \
  -o "$ROOT_DIR/build/tests/WindowStackChecks"
"$ROOT_DIR/build/tests/WindowStackChecks"
xcrun swiftc -module-cache-path "$ROOT_DIR/build/ModuleCache" \
  "$ROOT_DIR/grupico/grupico/Support/WindowGeometry.swift" \
  "$ROOT_DIR/grupico/grupico/Support/TabStripLayout.swift" \
  "$ROOT_DIR/tests/TabStripLayoutChecks.swift" \
  -o "$ROOT_DIR/build/tests/TabStripLayoutChecks"
"$ROOT_DIR/build/tests/TabStripLayoutChecks"
xcrun swiftc -module-cache-path "$ROOT_DIR/build/ModuleCache" \
  "$ROOT_DIR/grupico/grupico/Support/WindowGeometry.swift" \
  "$ROOT_DIR/grupico/grupico/Support/WindowLayoutChanges.swift" \
  "$ROOT_DIR/grupico/grupico/Support/WindowOrder.swift" \
  "$ROOT_DIR/grupico/grupico/Services/LiveWindowSynchronizer.swift" \
  "$ROOT_DIR/tests/LiveSynchronizationChecks.swift" \
  -o "$ROOT_DIR/build/tests/LiveSynchronizationChecks"
"$ROOT_DIR/build/tests/LiveSynchronizationChecks"
xcrun swiftc -module-cache-path "$ROOT_DIR/build/ModuleCache" \
  "$ROOT_DIR/grupico/grupico/Services/TabShortcutMonitor.swift" \
  "$ROOT_DIR/tests/TabShortcutChecks.swift" \
  -o "$ROOT_DIR/build/tests/TabShortcutChecks"
"$ROOT_DIR/build/tests/TabShortcutChecks"
xcrun swiftc -module-cache-path "$ROOT_DIR/build/ModuleCache" \
  "$ROOT_DIR/grupico/grupico/Models/AppGroupingRule.swift" \
  "$ROOT_DIR/tests/AppGroupingChecks.swift" \
  -o "$ROOT_DIR/build/tests/AppGroupingChecks"
"$ROOT_DIR/build/tests/AppGroupingChecks"
xcrun swiftc -module-cache-path "$ROOT_DIR/build/ModuleCache" \
  "$ROOT_DIR/grupico/grupico/Models/TabRenameRule.swift" \
  "$ROOT_DIR/tests/TabRenameChecks.swift" \
  -o "$ROOT_DIR/build/tests/TabRenameChecks"
"$ROOT_DIR/build/tests/TabRenameChecks"
xcrun swiftc -module-cache-path "$ROOT_DIR/build/ModuleCache" \
  "$ROOT_DIR/grupico/grupico/Models/TabRenameRule.swift" \
  "$ROOT_DIR/grupico/grupico/Models/ManagedWindow.swift" \
  "$ROOT_DIR/grupico/grupico/Models/WorkspaceDefinition.swift" \
  "$ROOT_DIR/grupico/grupico/Support/WorkspaceSelection.swift" \
  "$ROOT_DIR/tests/WorkspaceChecks.swift" \
  -o "$ROOT_DIR/build/tests/WorkspaceChecks"
"$ROOT_DIR/build/tests/WorkspaceChecks"
