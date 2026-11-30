#!/bin/sh
# Fails if any listed target's Linux object files ask to link full Foundation (Foundation, FoundationNetworking or
# FoundationXML). FoundationEssentials is allowed: these targets back Perry's providers, which can't load
# swift-corelibs-foundation beside a Darwin app's own Foundation.
#
# Run after `swift build` on Linux, from the package root:
#
#   Tools/check-foundation-free.sh SceneCore SceneGraph SceneFormats SceneUSD ...
set -eu

[ "$#" -gt 0 ] || { echo "usage: $0 TARGET..." >&2; exit 2; }
command -v readelf >/dev/null || { echo "readelf is required (binutils)" >&2; exit 2; }

status=0
for target in "$@"; do
    # The swift-build layout (.build/out/Intermediates.noindex/<package>.build/<config>/<target>-t.build), else the
    # native layout (.build/<triple>/<config>/<target>.build).
    directories=$(find .build -type d \( -name "$target-t.build" -o -name "$target.build" \) 2>/dev/null)
    objects=$(for directory in $directories; do find "$directory" -name '*.o'; done)
    if [ -z "$objects" ]; then
        echo "error: no object files for $target; build it first" >&2
        status=1
        continue
    fi
    offenders=""
    for object in $objects; do
        if readelf -p .swift1_autolink_entries "$object" 2>/dev/null \
            | grep -E -q -- '-l(Foundation|FoundationNetworking|FoundationXML)$'; then
            offenders="$offenders $object"
        fi
    done
    if [ -n "$offenders" ]; then
        echo "error: $target links full Foundation:" >&2
        for object in $offenders; do echo "    $object" >&2; done
        status=1
    else
        echo "$target: no full Foundation"
    fi
done
exit $status
