#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
PKG_DIR="$ROOT_DIR/engines/apple-swift"
OUT_DIR="$ROOT_DIR/native/bin"
OUT_BIN="$OUT_DIR/yohaku-engine"

mkdir -p "$OUT_DIR"

echo "[yohaku-engine] Building native Swift Package CLI (yohaku-engine)..."
swift build -c release --package-path "$PKG_DIR" --product yohaku-engine

BIN_PATH="$(swift build -c release --package-path "$PKG_DIR" --product yohaku-engine --show-bin-path)/yohaku-engine"
cp -f "$BIN_PATH" "$OUT_BIN"
chmod +x "$OUT_BIN"

echo "[yohaku-engine] Built successfully: $OUT_BIN"
