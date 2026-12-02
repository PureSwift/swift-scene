#!/bin/sh
# Fetches what the QuickDraw 3D tests and conformance check read from outside this package, into the given directory,
# laid out as the tests find them beside a checkout:
#
#     Tools/fetch-quickdraw3d-assets.sh <directory>
#     QUICKDRAW3D_ASSETS=<directory> swift test --filter "QuesaModelTests|ADCSampleModelTests"
#     sh Tools/quickdraw3d-abi/conformance/math-test.sh <directory>/Quesa <libQuickDraw3D>
#
# - <directory>/Quesa: Quesa's sample models and math test, with QuickDraw 3D 1.6's own output
#   (https://github.com/jwwalker/Quesa, BSD-3-Clause), for QuesaModelTests and math-test.sh.
# - <directory>/ADC-reference-library-2009-july: the QuickDraw 3D sample code projects whose models
#   ADCSampleModelTests reads, from a copy of Apple's July 2009 ADC Reference Library
#   (https://github.com/colemancda/ADC-reference-library-2009-july).
#
# Only those folders are fetched (a few megabytes). The commits go in <directory>/COMMITS; git's own files are removed.
set -eu

QUESA_COMMIT=a7dccbffb150a7590b5dea035f256d07c3c201de
ADC_COMMIT=40bbfb75fbca44be17a305321eaee3ab8382572b

if [ $# -ne 1 ]; then
    echo "usage: $0 <directory>" >&2
    exit 64
fi
directory=$1
commits="Quesa $QUESA_COMMIT
ADC $ADC_COMMIT"
if [ -f "$directory/COMMITS" ] && [ "$(cat "$directory/COMMITS")" = "$commits" ]; then
    echo "QuickDraw 3D assets are already in $directory"
    exit 0
fi

# fetch <repository> <commit> <into> <sparse pattern>...
fetch() {
    repository=$1 commit=$2 into=$3
    shift 3
    rm -rf "$into"
    mkdir -p "$into"
    git -C "$into" init --quiet
    git -C "$into" remote add origin "$repository"
    git -C "$into" sparse-checkout set --no-cone "$@"
    git -C "$into" fetch --quiet --depth 1 --filter=blob:none origin "$commit"
    git -C "$into" checkout --quiet FETCH_HEAD
    rm -rf "$into/.git"
}

mkdir -p "$directory"
rm -f "$directory/COMMITS"
fetch https://github.com/jwwalker/Quesa.git "$QUESA_COMMIT" "$directory/Quesa" \
    '/SDK/Models/' '/SDK/Extras/Math Test/'
fetch https://github.com/colemancda/ADC-reference-library-2009-july.git "$ADC_COMMIT" \
    "$directory/ADC-reference-library-2009-july" \
    '/samplecode/BackGround/' '/samplecode/qt3dtween/' '/samplecode/SimpleViewer/' \
    '/samplecode/ViewerFrameWorkSample/' '/samplecode/DroneZoneOld/' '/samplecode/ViewerCallbackSample/' \
    '/samplecode/CullGroupSample/'
echo "$commits" > "$directory/COMMITS"
echo "Fetched QuickDraw 3D assets into $directory"
