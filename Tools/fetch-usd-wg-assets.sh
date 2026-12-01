#!/bin/sh
# Fetches the USD Working Group's sample assets (https://github.com/usd-wg/assets, Apache-2.0) at the commit
# `usd-wg-reference.json` was recorded from, into the given directory, for `USDSampleAssetTests`:
#
#     Tools/fetch-usd-wg-assets.sh <directory>
#     USD_WG_ASSETS=<directory> swift test --filter USDSampleAssetTests
#
# Only the folders the reference covers are fetched (about 190 MB), leaving out three large files: UsdCookie,
# CarbonFrameBike and the teapot's animation cache. The commit goes in <directory>/COMMIT; git's own files are removed.
set -eu

COMMIT=091bb5c6f8eb665ad4cf9d6c10025cecc07eda88

if [ $# -ne 1 ]; then
    echo "usage: $0 <directory>" >&2
    exit 64
fi
directory=$1
if [ -f "$directory/COMMIT" ] && [ "$(cat "$directory/COMMIT")" = "$COMMIT" ]; then
    echo "USD Working Group assets at $COMMIT are already in $directory"
    exit 0
fi
rm -rf "$directory"
mkdir -p "$directory"
git -C "$directory" init --quiet
git -C "$directory" remote add origin https://github.com/usd-wg/assets.git
git -C "$directory" sparse-checkout set --no-cone \
    '/test_assets/' '/docs/' '/intent-vfx/' '!/intent-vfx/assets/teapot/teapot_animCycle.usd' \
    '/full_assets/' '!/full_assets/UsdCookie/' '!/full_assets/CarbonFrameBike/'
git -C "$directory" fetch --quiet --depth 1 --filter=blob:none origin "$COMMIT"
git -C "$directory" checkout --quiet FETCH_HEAD
rm -rf "$directory/.git"
echo "$COMMIT" > "$directory/COMMIT"
echo "Fetched USD Working Group assets at $COMMIT into $directory"
