#!/bin/bash
# Builds the test renderer (same drawing code as the app) and renders files to PNG:
#   tools/render.sh out-dir file...
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
swiftc -O -suppress-warnings -o build/toolpath-render Shared/*.swift tools/render/main.swift
out="$1"; shift
mkdir -p "$out"
for f in "$@"; do build/toolpath-render "$f" "$out/$(basename "$f").png" 1200 800 | tail -1; done
