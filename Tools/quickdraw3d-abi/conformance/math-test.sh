#!/bin/sh
# Runs Quesa's math test against libQuickDraw3D and compares what it prints with what QuickDraw 3D 1.6 printed.
#
#   sh Tools/quickdraw3d-abi/conformance/math-test.sh <Quesa checkout> <libQuickDraw3D> [<output directory>]
#
# With an output directory, the outputs and their differences are left there: expected.txt, actual.txt and
# differences.
#
# The test (SDK/Extras/Math Test/Math Test.cp) and 1.6's output (QD3D_1.6.txt beside it) are Quesa's. The test
# builds as written, but for two 64-bit fixes a ported program needs too: QuickDraw 3D's longs are TQ3Int32 and
# TQ3Uns32. compare-output.py compares the two, test by test, and math-test.known-differences says where
# they may differ.
set -eu

here=$(cd "$(dirname "$0")" && pwd)
include=$here/../../../Sources/CQuickDraw3D/include
test_dir="$1/SDK/Extras/Math Test"
library=$(cd "$(dirname "$2")" && pwd)/$(basename "$2")

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

sed -e 's/long reference/TQ3Int32 reference/' -e 's/unsigned long /TQ3Uns32 /' \
    "$test_dir/Math Test.cp" > "$work/MathTest.cpp"

# The functions Quesa added are left undefined, so they are NULL as they were in 1.6, which ld64 allows only by name.
undefined=
if [ "$(uname)" = Darwin ]; then
    for name in $(sed -n 's/.* \(Q3[A-Za-z0-9_]*\)(.*Q3_WEAK;/\1/p' "$here/shims/QuesaMath.h"); do
        undefined="$undefined -Wl,-U,_$name"
    done
fi

# shellcheck disable=SC2086
c++ -std=c++17 -w -I "$here/shims" -I "$include" "$work/MathTest.cpp" "$library" $undefined \
    -Wl,-rpath,"$(dirname "$library")" -o "$work/math-test"
"$work/math-test" > "$work/actual.txt"

# 1.6's output opens with comments saying where it came from, and blank lines.
sed -e '/^#/d' "$test_dir/QD3D_1.6.txt" | sed -e '/./,$!d' > "$work/expected.txt"
diff "$work/expected.txt" "$work/actual.txt" > "$work/differences" || true
if [ $# -ge 3 ]; then
    mkdir -p "$3"
    cp "$work/expected.txt" "$work/actual.txt" "$work/differences" "$3"
fi
python3 "$here/compare-output.py" "$work/expected.txt" "$work/actual.txt" "$here/math-test.known-differences"
