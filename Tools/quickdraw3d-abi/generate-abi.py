#!/usr/bin/env python3
"""Generates the QuickDraw 3D C ABI's export table from its headers.

    python3 Tools/quickdraw3d-abi/generate-abi.py

Reads every function the headers in Sources/CQuickDraw3D/include declare, from clang's AST, and writes:

    Tools/quickdraw3d-abi/symbols.txt           every exported function, one per line
    Sources/CQuickDraw3D/QuickDraw3D.exp        Mach-O's exported symbols list
    Sources/CQuickDraw3D/QuickDraw3D.vers       the ELF version script

Every function declared must be implemented in SceneQuickDraw3DABI, with `@c @implementation`: one that isn't is
named, and nothing is written.
"""

import json
import pathlib
import re
import subprocess
import sys

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parent.parent
TARGET = ROOT / "Sources" / "CQuickDraw3D"
INCLUDE = TARGET / "include"
IMPLEMENTATION = ROOT / "Sources" / "SceneQuickDraw3DABI"

# The ELF version every symbol carries. Programs record it, so it changes only with an incompatible ABI.
VERSION_TAG = "QUICKDRAW3D_1.6"


def declared() -> set[str]:
    """The functions the headers declare."""
    ast = subprocess.run(
        ["clang", "-Xclang", "-ast-dump=json", "-fsyntax-only", "-x", "c", "-I", str(INCLUDE),
         str(INCLUDE / "CQuickDraw3D.h")],
        capture_output=True, text=True, check=True,
    ).stdout
    names, file = set(), None
    for node in json.loads(ast)["inner"]:
        # A node's file is given only when it changes from the node before.
        file = node.get("loc", {}).get("file", file)
        if (node.get("kind") == "FunctionDecl" and (file or "").startswith(str(INCLUDE))
                and node["name"].startswith(("Q3", "CE"))):
            names.add(node["name"])
    return names


def implemented() -> set[str]:
    """The C functions SceneQuickDraw3DABI's Swift implements."""
    return {name for source in IMPLEMENTATION.glob("*.swift")
            for name in re.findall(r"^@c @implementation\s+public func (\w+)", source.read_text(), re.MULTILINE)}


def main() -> None:
    names = declared()
    missing = names - implemented()
    if missing:
        sys.exit("declared but not implemented: " + ", ".join(sorted(missing)))

    symbols = sorted(names)
    (HERE / "symbols.txt").write_text("\n".join(symbols) + "\n")
    (TARGET / "QuickDraw3D.exp").write_text("".join(f"_{name}\n" for name in symbols))
    (TARGET / "QuickDraw3D.vers").write_text(
        VERSION_TAG + " {\n  global:\n" + "".join(f"    {name};\n" for name in symbols) + "  local:\n    *;\n};\n")
    print(f"{len(symbols)} functions, every one implemented")


if __name__ == "__main__":
    main()
