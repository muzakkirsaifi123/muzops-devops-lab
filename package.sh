#!/usr/bin/env bash
# Builds distributable .tar.gz and .zip archives of labctl into dist/.
# Excludes runtime state (custom_images.txt, dashboard PID/log/pycache) and
# dev-only files (.git, .claude) — a fresh download should start clean.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VERSION="${1:-dev}"
PKG_NAME="labctl-${VERSION}"
DIST_DIR="$SCRIPT_DIR/dist"
STAGE_DIR="$DIST_DIR/$PKG_NAME"

echo "Packaging labctl ${VERSION}..."

rm -rf "$STAGE_DIR"
mkdir -p "$STAGE_DIR"

# Copy only what a downloaded copy should contain.
cp -r "$SCRIPT_DIR/bin" "$STAGE_DIR/"
cp "$SCRIPT_DIR/README.md" "$STAGE_DIR/"
cp -r "$SCRIPT_DIR/lib" "$STAGE_DIR/"
cp -r "$SCRIPT_DIR/dashboard" "$STAGE_DIR/"

# Strip runtime/dev artifacts that might exist in the working copy.
rm -rf "$STAGE_DIR/dashboard/__pycache__"
rm -f "$STAGE_DIR/dashboard/.dashboard.pid" "$STAGE_DIR/dashboard/.dashboard.log"

chmod +x "$STAGE_DIR/bin/labstart" "$STAGE_DIR/bin/labstop"

mkdir -p "$DIST_DIR"
( cd "$DIST_DIR" && tar -czf "${PKG_NAME}.tar.gz" "$PKG_NAME" )
( cd "$DIST_DIR" && zip -rq "${PKG_NAME}.zip" "$PKG_NAME" )

rm -rf "$STAGE_DIR"

echo "Done:"
echo "  $DIST_DIR/${PKG_NAME}.tar.gz"
echo "  $DIST_DIR/${PKG_NAME}.zip"
