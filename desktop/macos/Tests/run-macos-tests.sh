#!/usr/bin/env bash
# SPDX-License-Identifier: LicenseRef-MITNC-1.0
# Copyright (c) 2026 X2Ming
# Full macOS verification suite: shared engine + desktop backend + macOS Native FP64 + Swift native E2E tests

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MACOS_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
DESKTOP_DIR="$(cd "$MACOS_DIR/.." && pwd)"
REPO_ROOT="$(cd "$DESKTOP_DIR/.." && pwd)"

echo "============================================================"
echo "1. Shared Optical Engine Tests (8 suites)"
echo "============================================================"
cd "$REPO_ROOT"
for f in tests/check-menu.cjs tests/repair.cjs tests/core.cjs tests/transition.cjs tests/optics.cjs tests/psf.cjs tests/field.cjs tests/real.cjs; do
  echo ">>> $f"
  node "$f"
done

echo ""
echo "============================================================"
echo "2. Desktop Backend & macOS Native FP64 Acceleration Tests"
echo "============================================================"
node desktop/tests/bands.cjs /tmp --gpu
for f in \
  desktop/tests/photo.cjs \
  desktop/tests/photo-gentle.cjs \
  desktop/tests/photo-bridge.cjs \
  desktop/tests/v6-optical-knee.cjs \
  desktop/tests/v5-ranges.cjs \
  desktop/tests/v5-curves.cjs \
  desktop/tests/v4-filters.cjs \
  desktop/tests/v4-optics.cjs \
  desktop/tests/v3-accelerate.cjs \
  desktop/tests/upoint.cjs \
  desktop/tests/v3-selection.cjs \
  desktop/tests/v3-grades.cjs \
  desktop/tests/v3-zone-masks.cjs \
  desktop/tests/v3-presets.cjs \
  desktop/tests/v3-ps-prepare.cjs \
  desktop/tests/v3-reedit.cjs \
  desktop/tests/v3-host-layers.cjs \
  desktop/tests/v3-dirty.cjs \
  desktop/tests/v3-memory.cjs \
  desktop/tests/v3-stability.cjs \
  desktop/tests/v3-picking.cjs \
  desktop/tests/v3-star-energy.cjs; do
  echo ">>> $f"
  node "$f"
done

echo ""
echo "============================================================"
echo "3. Swift macOS Native Core, TIFF, ZIP, Worker, Lab & UI Tests"
echo "============================================================"
SWIFT_CACHE="/tmp/starsoft-swift-module-cache"
TEST_BIN="/tmp/starsoft-macos-native-tests"
mkdir -p "$SWIFT_CACHE"
TMPDIR=/tmp CLANG_MODULE_CACHE_PATH="$SWIFT_CACHE" swiftc -O \
  -module-cache-path "$SWIFT_CACHE" \
  -target "$(uname -m)-apple-macosx13.0" \
  -framework Cocoa \
  -framework CoreGraphics \
  -framework ImageIO \
  -framework SceneKit \
  -lcompression \
  "$MACOS_DIR/Sources/Models.swift" \
  "$MACOS_DIR/Sources/AppPaths.swift" \
  "$MACOS_DIR/Sources/ColorAndTiffIO.swift" \
  "$MACOS_DIR/Sources/ProjectZipIO.swift" \
  "$MACOS_DIR/Sources/WorkerHost.swift" \
  "$MACOS_DIR/Sources/PhotoshopBridge.swift" \
  "$MACOS_DIR/Sources/LabEngine.swift" \
  "$MACOS_DIR/Sources/Theme.swift" \
  "$MACOS_DIR/Sources/Motion.swift" \
  "$MACOS_DIR/Sources/FilterLayers.swift" \
  "$MACOS_DIR/Sources/StarRange.swift" \
  "$MACOS_DIR/Sources/FilterPanel.swift" \
  "$MACOS_DIR/Sources/CurveEditorView.swift" \
  "$MACOS_DIR/Sources/ViewportView.swift" \
  "$MACOS_DIR/Sources/StartupIntro.swift" \
  "$MACOS_DIR/Sources/LabWindowController.swift" \
  "$MACOS_DIR/Sources/MainWindowController.swift" \
  "$MACOS_DIR/Sources/MainWindow+UPointAndSheets.swift" \
  "$SCRIPT_DIR/MacNativeTests.swift" \
  -o "$TEST_BIN"

cd "$REPO_ROOT"
"$TEST_BIN"
rm -f "$TEST_BIN"

echo ""
echo "============================================================"
echo "ALL MACOS ENGINE, BACKEND, ACCELERATION & NATIVE TESTS PASSED!"
echo "============================================================"
