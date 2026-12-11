#!/bin/bash
# Builds SceneCore, SceneGraph, SceneGL, Physics3D, ScenePhysics and SceneArchive as Embedded Swift for each target, over SwiftMath
# and BinaryParsing, and lists the outside symbols each needs: Linux on this machine's architecture (the toolchain has
# Embedded's hosted standard library only for its own), x86_64 bare metal, and wasm32, which AppRuntime's guests are
# built for.
#
#   Tools/build-embedded.sh
#
# Needs a Swift toolchain with the Embedded standard library, such as the swift:6.4 image:
#
#   docker run --rm -v "$PWD:/src" -w /src swift:6.4.2 Tools/build-embedded.sh
#
# SwiftMath and BinaryParsing come from the package's own checkouts, resolved if need be, or from SWIFT_MATH_DIR and
# BINARY_PARSING_DIR.

set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
targets=(${EMBEDDED_TARGETS:-$(uname -m)-unknown-linux-gnu x86_64-unknown-none-elf wasm32-unknown-none-wasm})
build="${EMBEDDED_BUILD_DIR:-$root/.build/embedded}"
math="${SWIFT_MATH_DIR:-$root/.build/checkouts/swift-math}"
parsing="${BINARY_PARSING_DIR:-$root/.build/checkouts/swift-binary-parsing}"

if [ ! -d "$math/Sources/SwiftMath" ] || [ ! -d "$parsing/Sources/BinaryParsing" ]; then
    (cd "$root" && swift package resolve)
fi

# A module's sources, in a stable order.
sources() {
    local files=()
    while IFS= read -r -d '' file; do files+=("$file"); done < <(find "$1" -name '*.swift' -print0 | sort -z)
    printf '%s\0' "${files[@]}"
}

status=0
for target in "${targets[@]}"; do
    out="$build/$target"
    mkdir -p "$out"
    built=()
    for module in SwiftMath BinaryParsing SceneCore SceneGraph SceneGL Physics3D ScenePhysics SceneArchive; do
        if [ "$module" = SwiftMath ]; then
            directory="$math/Sources/SwiftMath"
            package=()
        elif [ "$module" = BinaryParsing ]; then
            directory="$parsing/Sources/BinaryParsing"
            # Its macros are declared, not used, so no plugin is needed to build it.
            package=(-package-name swift_binary_parsing -enable-experimental-feature Lifetimes
                -enable-experimental-feature Extern)
        else
            directory="$root/Sources/$module"
            package=(-package-name SwiftScene)
        fi
        files=()
        while IFS= read -r -d '' file; do files+=("$file"); done < <(sources "$directory")
        if ! swiftc -enable-experimental-feature Embedded -wmo -parse-as-library -Osize -swift-version 6 \
            -target "$target" -I "$out" -module-name "$module" "${package[@]}" \
            -emit-module -emit-module-path "$out/$module.swiftmodule" \
            -c -o "$out/$module.o" "${files[@]}"; then
            echo "error: $module doesn't build as Embedded Swift for $target" >&2
            status=1
            continue 2
        fi
        built+=("$out/$module.o")
    done
    # Each component type's metadata, which EntityStore keys components by, must be exported by the module that
    # declares it: a local copy there gives the type a second identity, and its components go missing elsewhere.
    # (ScenePhysics' mangled name reuses the word "Physics" for PhysicsBodyComponent: `0B13BodyComponent`.)
    for component in SceneCore:9SceneCore14LocalTransform SceneCore:9SceneCore6Parent SceneCore:9SceneCore10Visibility \
        ScenePhysics:12ScenePhysics0B13BodyComponent; do
        module="${component%%:*}"
        symbol="\$e${component#*:}VMf"
        exported=$(llvm-nm --defined-only --extern-only --format=just-symbols "$out/$module.o")
        if ! grep -qxF "$symbol" <<< "$exported"; then
            echo "error: $module doesn't export $symbol for $target" >&2
            status=1
        fi
    done
    # The symbols the modules need from outside themselves, together.
    defined=$(llvm-nm --defined-only --format=just-symbols "${built[@]}" 2>/dev/null | sort -u)
    undefined=$(llvm-nm --undefined-only --format=just-symbols "${built[@]}" 2>/dev/null | sort -u \
        | comm -23 - <(echo "$defined") | tr '\n' ' ')
    echo "ok: $target${undefined:+ (needs: $undefined)}"
done
exit $status
