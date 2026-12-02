#!/bin/sh
# Checks that a built libQuickDraw3D exports exactly the functions QuickDraw 3D's headers declare: symbols.txt,
# no more and no fewer.
#
#   sh Tools/quickdraw3d-abi/check-exports.sh <libQuickDraw3D.so or .dylib>
set -eu

here=$(cd "$(dirname "$0")" && pwd)
exported=$(mktemp)
trap 'rm -f "$exported"' EXIT

if [ "$(uname)" = Darwin ]; then
    nm -gU "$1" | awk '{ print $3 }' | sed 's/^_//'
else
    nm -D --defined-only "$1" | awk '$2 == "T" { print $3 }' | sed 's/@.*//'
fi | sort > "$exported"

if diff "$here/symbols.txt" "$exported"; then
    echo "$(wc -l < "$exported" | tr -d ' ') functions exported, as the headers declare"
else
    echo "$1 exports other than symbols.txt: < missing, > extra" >&2
    exit 1
fi
