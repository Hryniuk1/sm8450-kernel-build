#!/usr/bin/env bash
# Upload (or replace) the stock boot.img that the workflow uses as the source
# of truth for the kernel vermagic and .config.
#
# Usage: tools/update-boot-image.sh [path/to/boot.img] [owner/repo]
set -euo pipefail

img="${1:-boot.img}"
repo="${2:-Hryniuk1/sm8450-kernel-build}"
tag="stock-boot"

[ -f "$img" ] || { echo "error: $img not found" >&2; exit 1; }

size=$(( $(stat -c %s "$img") / 1024 / 1024 ))
echo "boot.img: $img (${size} MiB)"
echo "repo:     $repo"
echo "release:  $tag"

# The release asset must be named boot.img; copy if the input has another name.
tmpdir="$(mktemp -d)"
trap 'rm -rf "$tmpdir"' EXIT
cp "$img" "$tmpdir/boot.img"

if gh release view "$tag" -R "$repo" >/dev/null 2>&1; then
  gh release upload "$tag" "$tmpdir/boot.img" -R "$repo" --clobber
else
  gh release create "$tag" "$tmpdir/boot.img" -R "$repo" \
    --title "Stock boot image" \
    --notes "Source of truth for the kernel vermagic and .config used by the build workflow. Update with tools/update-boot-image.sh."
fi

echo "done. The workflow will pick it up on the next run."
