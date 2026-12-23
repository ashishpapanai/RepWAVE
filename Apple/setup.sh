#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
curl -fL --retry 2 https://github.com/ggml-org/llama.cpp/releases/download/b6000/llama-b6000-xcframework.zip -o "$tmp/llama.zip"
echo "2689739518e0f7becde5bd86874011f8ec89c30d2d1db40fc35efafdd3174ecb  $tmp/llama.zip" | shasum -a 256 -c -
ditto -x -k "$tmp/llama.zip" "$tmp/unpacked"
framework=$(find "$tmp/unpacked" -name llama.xcframework -type d -print -quit)
test -n "$framework"
ditto "$framework" llama.xcframework
xcodegen generate
