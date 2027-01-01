#!/usr/bin/env bash
# SPDX-License-Identifier: LicenseRef-MITNC-1.0
# Copyright (c) 2026 X2Ming
# Build MingStarSoft Desktop · Lab 0.9.1 beta for macOS -> desktop/dist-macos/MingStarSoftDesktop.app

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DESKTOP_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
REPO_ROOT="$(cd "$DESKTOP_DIR/.." && pwd)"
DIST_DIR="$DESKTOP_DIR/dist-macos"
WIN_DIST_COMPAT="$DESKTOP_DIR/dist"
APP_BUNDLE="$DIST_DIR/MingStarSoftDesktop.app"
CONTENTS="$APP_BUNDLE/Contents"
MACOS_BIN="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"
RUNTIME="$RESOURCES/runtime"

BUNDLE_NODE=0
for arg in "$@"; do
  if [[ "$arg" == "--bundle-node" ]]; then
    BUNDLE_NODE=1
  fi
done

echo "[MingStarSoft macOS] Preparing bundle layout at $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_BIN" "$RUNTIME" "$WIN_DIST_COMPAT"

# 1. Build macOS Native FP64 N-API accelerator
NODE_INC=""
for candidate in \
  "/opt/homebrew/include/node" \
  "/usr/local/include/node" \
  "$(dirname "$(command -v node)")/../include/node"; do
  if [[ -f "$candidate/node_api.h" ]]; then
    NODE_INC="$candidate"
    break
  fi
done

ACCEL_SRC="$SCRIPT_DIR/accel/starsoft_accel.mm"
ACCEL_OUT="$SCRIPT_DIR/accel/starsoft_accel.node"
if [[ -n "$NODE_INC" ]]; then
  echo "[MingStarSoft macOS] Compiling starsoft_accel.node (headers: $NODE_INC)..."
  clang++ -mmacosx-version-min=13.0 -O3 -ffp-contract=off -std=c++17 -bundle -undefined dynamic_lookup \
    -DNODE_GYP_MODULE_NAME=starsoft_accel \
    -I"$NODE_INC" \
    "$ACCEL_SRC" \
    -o "$ACCEL_OUT" \
    -framework Foundation
fi

# 2. Extract ps-preamble.js from MingStarSoft.psjs
echo "[MingStarSoft macOS] Extracting ps-preamble.js..."
node -e '
const fs = require("node:fs");
const psjs = fs.readFileSync(process.argv[1], "utf8");
const token = "try{await starMain(";
const idx = psjs.lastIndexOf(token);
if (idx < 0) throw new Error("Missing starMain entry in MingStarSoft.psjs");
fs.writeFileSync(process.argv[2], psjs.slice(0, idx), "utf8");
' "$REPO_ROOT/MingStarSoft.psjs" "$RUNTIME/ps-preamble.js"

# 3. Copy runtime JS, Python, native accelerator, and docs
MODULES=(
  "filters.cjs"
  "photo.cjs"
  "interactive.cjs"
  "ranked-stars.cjs"
  "micro-stars.cjs"
  "range-draft.cjs"
  "selection.cjs"
  "zone-masks.cjs"
  "optical-mix.cjs"
  "frame-cache.cjs"
  "presets.cjs"
  "ps-plan.cjs"
  "gpu.cjs"
  "bands.cjs"
  "catalog.cjs"
  "worker.cjs"
  "photoshop.js"
  "lab_runner.py"
)
for f in "${MODULES[@]}"; do
  cp -f "$DESKTOP_DIR/$f" "$RUNTIME/$f"
  cp -f "$DESKTOP_DIR/$f" "$WIN_DIST_COMPAT/$f"
done
cp -f "$REPO_ROOT/plugin/engine.js" "$RUNTIME/engine.js"
cp -f "$REPO_ROOT/plugin/engine.js" "$WIN_DIST_COMPAT/engine.js"
cp -f "$REPO_ROOT/LICENSE" "$RUNTIME/LICENSE"
cp -f "$RUNTIME/ps-preamble.js" "$WIN_DIST_COMPAT/ps-preamble.js"
if [[ -n "$NODE_INC" && -f "$ACCEL_OUT" ]]; then
  cp -f "$ACCEL_OUT" "$RUNTIME/starsoft_accel.node"
  cp -f "$ACCEL_OUT" "$WIN_DIST_COMPAT/starsoft_accel.node"
else
  echo "[MingStarSoft macOS] No node_api.h, using portable CPU rendering."
fi

# 4. Syntax-check JS components
echo "[MingStarSoft macOS] Syntax-checking JS runtime modules..."
for f in filters.cjs photo.cjs interactive.cjs ranked-stars.cjs micro-stars.cjs range-draft.cjs selection.cjs zone-masks.cjs optical-mix.cjs frame-cache.cjs presets.cjs ps-plan.cjs gpu.cjs bands.cjs catalog.cjs worker.cjs engine.js; do
  node --check "$RUNTIME/$f"
done
node -e 'const fs=require("node:fs"); new (Object.getPrototypeOf(async()=>{}).constructor)(fs.readFileSync(process.argv[1],"utf8"));' "$RUNTIME/photoshop.js"

# 5. Generate controls.json from worker.cjs
echo "[MingStarSoft macOS] Generating controls.json..."
node -e '
const { controls, grades, coreStyles, filterKeys } = require(process.argv[1]);
require("node:fs").writeFileSync(process.argv[2], JSON.stringify({ controls, grades, coreStyles, filterKeys }));
' "$RUNTIME/worker.cjs" "$RUNTIME/controls.json"
cp -f "$RUNTIME/controls.json" "$WIN_DIST_COMPAT/controls.json"

# Optional bundled Node.js runtime
if [[ "$BUNDLE_NODE" -eq 1 ]]; then
  NODE_SRC="$(command -v node)"
  echo "[MingStarSoft macOS] Bundling Node.js runtime from $NODE_SRC..."
  cp -f "$NODE_SRC" "$RUNTIME/node"
  chmod +x "$RUNTIME/node"
  notice="$DESKTOP_DIR/notices/node-$(node --version)-LICENSE.txt"
  if [[ ! -f "$notice" ]]; then
    notice="$(dirname "$NODE_SRC")/../share/doc/node/LICENSE"
  fi
  if [[ ! -f "$notice" ]]; then
    echo "Missing Node license for $(node --version). Add it to desktop/notices before bundling." >&2
    exit 1
  fi
  cp "$notice" "$RUNTIME/NODE-LICENSE.txt"
fi

# 6. Build macOS AppIcon.icns from MingStarSoft_Icon_128.png (standard PNG-in-ICNS)
ICON_PNG="$DESKTOP_DIR/assets/MingStarSoft_Icon_128.png"
cp -f "$ICON_PNG" "$RESOURCES/MingStarSoft_Icon_128.png"
ICON_TMP="$DIST_DIR/.icon-tmp"
rm -rf "$ICON_TMP"
mkdir -p "$ICON_TMP"
sips -s format png -z 128 128 "$ICON_PNG" --out "$ICON_TMP/128.png" >/dev/null
sips -s format png -z 256 256 "$ICON_PNG" --out "$ICON_TMP/256.png" >/dev/null
sips -s format png -z 512 512 "$ICON_PNG" --out "$ICON_TMP/512.png" >/dev/null
node -e '
const fs = require("node:fs");
const dir = process.argv[1], out = process.argv[2];
const entries = [["ic07", "128.png"], ["ic08", "256.png"], ["ic09", "512.png"]].map(([tag, file]) => {
  const data = fs.readFileSync(dir + "/" + file);
  const hdr = Buffer.alloc(8);
  hdr.write(tag, 0, 4, "ascii");
  hdr.writeUInt32BE(data.length + 8, 4);
  return Buffer.concat([hdr, data]);
});
const body = Buffer.concat(entries);
const top = Buffer.alloc(8);
top.write("icns", 0, 4, "ascii");
top.writeUInt32BE(body.length + 8, 4);
fs.writeFileSync(out, Buffer.concat([top, body]));
' "$ICON_TMP" "$RESOURCES/AppIcon.icns"
rm -rf "$ICON_TMP"

# 7. Write Info.plist
cat > "$CONTENTS/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleExecutable</key>
    <string>MingStarSoftDesktop</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.xming.starsoft.desktop</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>MingStarSoft Pro</string>
    <key>CFBundleDisplayName</key>
    <string>MingStarSoft Pro</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.9.1</string>
    <key>NSHumanReadableCopyright</key>
    <string>© 2026 X_ming · https://github.com/X2Ming</string>
    <key>CFBundleVersion</key>
    <string>901.2</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSRequiresAquaSystemAppearance</key>
    <false/>
    <key>CFBundleDocumentTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeName</key>
            <string>MingStarSoft Project</string>
            <key>CFBundleTypeExtensions</key>
            <array><string>msf</string><string>starsoft</string></array>
            <key>CFBundleTypeRole</key>
            <string>Editor</string>
        </dict>
        <dict>
            <key>CFBundleTypeName</key>
            <string>TIFF Image</string>
            <key>CFBundleTypeExtensions</key>
            <array><string>tif</string><string>tiff</string></array>
            <key>CFBundleTypeRole</key>
            <string>Viewer</string>
        </dict>
    </array>
</dict>
</plist>
EOF

# 8. Compile Native Swift App
echo "[MingStarSoft macOS] Compiling MingStarSoftDesktop Swift native binary..."
SWIFT_SOURCES=(
  "$SCRIPT_DIR/Sources/Models.swift"
  "$SCRIPT_DIR/Sources/AppPaths.swift"
  "$SCRIPT_DIR/Sources/ColorAndTiffIO.swift"
  "$SCRIPT_DIR/Sources/ProjectZipIO.swift"
  "$SCRIPT_DIR/Sources/WorkerHost.swift"
  "$SCRIPT_DIR/Sources/PhotoshopBridge.swift"
  "$SCRIPT_DIR/Sources/LabEngine.swift"
  "$SCRIPT_DIR/Sources/Theme.swift"
  "$SCRIPT_DIR/Sources/Motion.swift"
  "$SCRIPT_DIR/Sources/FilterLayers.swift"
  "$SCRIPT_DIR/Sources/StarRange.swift"
  "$SCRIPT_DIR/Sources/FilterPanel.swift"
  "$SCRIPT_DIR/Sources/CurveEditorView.swift"
  "$SCRIPT_DIR/Sources/ViewportView.swift"
  "$SCRIPT_DIR/Sources/StartupIntro.swift"
  "$SCRIPT_DIR/Sources/LabWindowController.swift"
  "$SCRIPT_DIR/Sources/MainWindowController.swift"
  "$SCRIPT_DIR/Sources/MainWindow+UPointAndSheets.swift"
  "$SCRIPT_DIR/Sources/main.swift"
)

SWIFT_CACHE="/tmp/starsoft-swift-module-cache"
mkdir -p "$SWIFT_CACHE"
TMPDIR=/tmp CLANG_MODULE_CACHE_PATH="$SWIFT_CACHE" swiftc -O \
  -module-cache-path "$SWIFT_CACHE" \
  -target "$(uname -m)-apple-macosx13.0" \
  -framework Cocoa \
  -framework CoreGraphics \
  -framework ImageIO \
  -framework SceneKit \
  -lcompression \
  "${SWIFT_SOURCES[@]}" \
  -o "$MACOS_BIN/MingStarSoftDesktop"

# 9. Ad-hoc codesign for smooth local launch on Apple Silicon
if command -v codesign >/dev/null 2>&1; then
  codesign --force --deep --sign - "$APP_BUNDLE"
  codesign --verify --deep --strict "$APP_BUNDLE"
fi

echo "[MingStarSoft macOS] Build succeeded:"
ls -lh "$MACOS_BIN/MingStarSoftDesktop" "$RUNTIME/controls.json"
if [[ -f "$RUNTIME/starsoft_accel.node" ]]; then ls -lh "$RUNTIME/starsoft_accel.node"; fi
du -sh "$APP_BUNDLE"
