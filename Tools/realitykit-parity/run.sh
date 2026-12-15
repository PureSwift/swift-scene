#!/bin/bash
# Compares Apple's RealityKit API with SceneReality's: run.sh [--types | --missing PREFIX | --overloads], on a Mac.
#
# By default it's macOS's API with what `swift build` made. With PLATFORM=ios or PLATFORM=visionos it's theirs, with what's
# built here for a device, so that what's compiled for those alone is compared as well.
set -e
cd "$(dirname "$0")/../.."
case "${PLATFORM:-macos}" in
  macos) name=macosx triple=arm64-apple-macos ours=15.0 ;;
  ios) name=iphoneos triple=arm64-apple-ios ours=18.0 ;;
  visionos) name=xros triple=arm64-apple-xros ours=2.0 ;;
  *) echo "PLATFORM is macos, ios or visionos" >&2; exit 1 ;;
esac
out=${PARITY_DIR:-.build/realitykit-parity}/$name
build=.build
sdk=$(xcrun --sdk $name --show-sdk-path)
version=$(xcrun --sdk $name --show-sdk-version)
extract="xcrun swift-symbolgraph-extract -sdk $sdk -minimum-access-level public -skip-synthesized-members"
if [ ! -f "$out/apple/RealityFoundation.symbols.json" ]; then
  mkdir -p "$out/apple"
  for module in RealityFoundation RealityKit _RealityKit_SwiftUI _RealityKit_ComputeGraph; do
    $extract -module-name $module -target "$triple${version%%.*}.0" -output-dir "$out/apple"
  done
fi
modules="SceneCore SceneReality SceneRealityPhysics SceneRealityText SceneRealityUI SceneRealityComputeGraph"
if [ $name != macosx ]; then
  build=$(cd "$out" && pwd)/build
  for module in $modules; do
    swift build --target $module --scratch-path "$build" --triple $triple$ours --sdk "$sdk" >&2
  done
fi
products=$(dirname "$(find "$build"/out/Products/Debug* "$build"/debug/ -maxdepth 2 -name "SceneReality.swiftmodule" 2>/dev/null | head -1)")
maps=(-Xcc -isysroot -Xcc "$sdk")
for flag in $(pkg-config --cflags freetype2 fontconfig sdl3 box3d 2>/dev/null); do maps+=(-Xcc "$flag"); done
while read -r map; do maps+=(-Xcc "-fmodule-map-file=$map"); done < <(
  find "$PWD/Sources" "$build/checkouts" "$build/out/Intermediates.noindex/GeneratedModuleMaps"* -name "*.modulemap" -not -path "*/Tests/*" 2>/dev/null \
    | xargs grep -lE "module (CSystemZlib|CFontConfig|CFreeType|CSDL3?|CBox3D|CBox3DInternal|CQuickDraw3D) " | sort -u)
rm -rf "$out/ours"; mkdir -p "$out/ours"
for module in $modules; do
  $extract -module-name $module -I "$products" -F "$products" "${maps[@]}" -target $triple$ours -output-dir "$out/ours"
done
python3 Tools/realitykit-parity/parity.py "$out/apple" "$out/ours" "$@"
