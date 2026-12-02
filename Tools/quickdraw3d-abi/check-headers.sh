#!/bin/sh
# Compiles the QuickDraw 3D headers alone, as C89, C99, C++98 and C++17, with no
# warnings allowed: a game's sources include them under any of those.
set -e
include="$(dirname "$0")/../../Sources/CQuickDraw3D/include"
for language in "c -std=gnu89" "c -std=c99" "c++ -std=c++98" "c++ -std=c++17"; do
    set -- $language
    echo '#include "CQuickDraw3D.h"' | ${CC:-cc} -fsyntax-only -x "$1" "$2" -Wall -Wextra -Werror -I "$include" -
    echo "headers compile as $2"
done
