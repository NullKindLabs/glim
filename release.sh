#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

version="${1:-0.0.2}"
build_number="${2:-2}"
out_dir=".build/release-dist"
stage="$(mktemp -d "${TMPDIR:-/tmp}/glim-dmg.XXXXXX")"
trap 'rm -rf "$stage"' EXIT

echo "Building Glim ${version} (ad-hoc signed for public distribution)..."
GLIM_VERSION="$version" GLIM_BUILD_NUMBER="$build_number" GLIM_SIGN_IDENTITY=- ./build.sh

codesign --verify --deep --strict .build/Glim.app
.build/Glim.app/Contents/MacOS/Glim --smoke-test

mkdir -p "$out_dir"
rm -f "$out_dir/Glim-${version}-arm64.dmg" "$out_dir/SHA256SUMS.txt"

ditto .build/Glim.app "$stage/Glim.app"
ln -s /Applications "$stage/Applications"

hdiutil create \
  -volname "Glim ${version}" \
  -srcfolder "$stage" \
  -ov \
  -format UDZO \
  -imagekey zlib-level=9 \
  "$out_dir/Glim-${version}-arm64.dmg"

(cd "$out_dir" && shasum -a 256 "Glim-${version}-arm64.dmg" > SHA256SUMS.txt)
echo "Ready:"
ls -lh "$out_dir"
cat "$out_dir/SHA256SUMS.txt"
