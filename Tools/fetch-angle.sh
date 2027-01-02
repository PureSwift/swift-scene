#!/bin/sh
# Fetches ANGLE, which draws OpenGL ES with Metal, into the given directory, for macOS on Apple silicon:
#
#     Tools/fetch-angle.sh <directory>
#     SCENE_GL_PROFILE=es SDL_OPENGL_ES_DRIVER=1 ANGLE_DEFAULT_PLATFORM=metal \
#         SDL_EGL_LIBRARY=<directory>/libEGL.dylib SDL_OPENGL_LIBRARY=<directory>/libGLESv2.dylib swift test
#
# Apple's OpenGL draws without the GPU on a virtual machine, as GitHub's are, and takes seconds to make each shader
# ready; Metal has the GPU there. Without ANGLE_DEFAULT_PLATFORM, ANGLE draws with Apple's OpenGL.
#
# The libraries are Electron's (https://github.com/electron/electron), with its licenses beside them. Electron 43 is the
# last with ANGLE as libraries of its own. About 120 MB is fetched, and two libraries kept.
set -eu

VERSION=v43.8.13
SHA256=82ed76b2e3e1c8c670e135e081aa6e3b72015e72b3829cc88427c272e5489d5e

if [ $# -ne 1 ]; then
    echo "usage: $0 <directory>" >&2
    exit 64
fi
directory=$1
if [ -f "$directory/VERSION" ] && [ "$(cat "$directory/VERSION")" = "$VERSION" ]; then
    echo "ANGLE is already in $directory"
    exit 0
fi

scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
curl -fsSL --retry 3 -o "$scratch/electron.zip" \
    "https://github.com/electron/electron/releases/download/$VERSION/electron-$VERSION-darwin-arm64.zip"
echo "$SHA256  $scratch/electron.zip" | shasum -a 256 -c - >/dev/null
unzip -q "$scratch/electron.zip" -d "$scratch/electron"

mkdir -p "$directory"
rm -f "$directory/VERSION"
for library in libEGL.dylib libGLESv2.dylib; do
    cp "$(find "$scratch/electron" -name "$library" -type f | head -1)" "$directory/$library"
done
cp "$scratch/electron/LICENSE" "$scratch/electron/LICENSES.chromium.html" "$directory"
echo "$VERSION" > "$directory/VERSION"
echo "Fetched ANGLE into $directory"
