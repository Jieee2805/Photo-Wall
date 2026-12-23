#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SRC_DIR="$ROOT_DIR/native/yohaku-engine"
OUT_DIR="$ROOT_DIR/native/bin"
OUT_BIN="$OUT_DIR/yohaku-engine"

mkdir -p "$OUT_DIR"

echo "[yohaku-engine] Compiling native Swift Metal/CoreImage/AVFoundation engine..."
swiftc -O -whole-module-optimization \
  -parse-as-library \
  -framework Foundation \
  -framework CoreGraphics \
  -framework CoreImage \
  -framework CoreText \
  -framework CoreMedia \
  -framework CoreVideo \
  -framework ImageIO \
  -framework AVFoundation \
  -framework AppKit \
  -framework Metal \
  -framework SceneKit \
  -framework Photos \
  -framework UniformTypeIdentifiers \
  "$SRC_DIR/main.swift" \
  "$SRC_DIR/Models.swift" \
  "$SRC_DIR/MotionPhotoParser.swift" \
  "$SRC_DIR/PBRStudioRenderer.swift" \
  "$SRC_DIR/ProceduralMaterials.swift" \
  "$SRC_DIR/HDRCompositor.swift" \
  "$SRC_DIR/LiveVideoRenderer.swift" \
  -o "$OUT_BIN"

chmod +x "$OUT_BIN"
echo "[yohaku-engine] Built successfully: $OUT_BIN"
