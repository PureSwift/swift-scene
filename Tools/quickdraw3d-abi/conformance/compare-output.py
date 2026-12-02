#!/usr/bin/env python3
"""Compares what a Quesa test printed against libQuickDraw3D with what it printed against QuickDraw 3D 1.6.

    python3 compare-output.py <expected> <actual> <known differences>

Each output is a run of tests, a test's name at the start of a line and what it printed indented below it, in
phases a line of words names ("Same Parameter", "singular"); a handler's ">>> " line is output too. Values compare
as numbers, to a relative or absolute 1e-5, since 1.6 ran on a PowerPC's float and printed six significant figures;
-0 is 0, and a matrix 1.6 printed across lines is one value. A phase whose output differs fails, unless the known
differences file names it, or its test, with why, on a line of its own:

    Q3Matrix4x4_Invert/singular: 1.6 inverts a singular matrix into garbage.

A known difference that no longer differs is reported, so the list can be kept true, but doesn't fail: some differ
only in a debug build.
"""

import math
import re
import sys

NUMBER = re.compile(r"[-+]?(?:nan|inf|\d+\.?\d*(?:e[-+]?\d+)?|\.\d+(?:e[-+]?\d+)?)", re.I)


PHASE = re.compile(r"[A-Za-z][A-Za-z -]*")


def tests(path: str) -> dict[str, list[str]]:
    """Each phase's output lines, keyed `test/phase`, or `test` before its first phase. A value 1.6 printed across
    lines is joined into one."""
    result: dict[str, list[str]] = {}
    test = key = None
    for line in open(path).read().splitlines():
        if not line.strip() or line.startswith("==="):
            continue
        text = line.strip()
        if not line.startswith((" ", ">>>")):
            test = key = text
            result.setdefault(key, [])
            continue
        if PHASE.fullmatch(text) and not text.startswith("kQ3"):
            key = f"{test}/{text}"
            result.setdefault(key, [])
            continue
        lines = result[key]
        if lines and lines[-1].endswith(","):
            lines[-1] += text
        else:
            lines.append(text)
    return result


def same_number(a: str, b: str) -> bool:
    x, y = float(a), float(b)
    if math.isnan(x) or math.isnan(y):
        return math.isnan(x) and math.isnan(y)
    return abs(x - y) <= max(1e-5, 1e-5 * max(abs(x), abs(y)))


def same_line(a: str, b: str) -> bool:
    if NUMBER.sub("#", a) != NUMBER.sub("#", b):
        return False
    return all(same_number(x, y) for x, y in zip(NUMBER.findall(a), NUMBER.findall(b)))


def main() -> None:
    expected, actual = tests(sys.argv[1]), tests(sys.argv[2])
    known = {}
    for line in open(sys.argv[3]).read().splitlines():
        if line.strip() and not line.startswith("#"):
            name, _, why = line.partition(":")
            known[name.strip()] = why.strip()

    failures = matched = 0
    differing = set()
    for key, lines in expected.items():
        got = actual.get(key)
        if got is not None and len(got) == len(lines) and all(map(same_line, lines, got)):
            matched += 1
            continue
        differing.add(key)
        if key in known or key.split("/")[0] in known:
            continue
        failures += 1
        print(f"{key} differs from 1.6:")
        for line in lines:
            print(f"    1.6: {line}")
        for line in got if got is not None else ["(not run)"]:
            print(f"    now: {line}")
    for key in known:
        if key not in expected:
            failures += 1
            print(f"{key} is a known difference, but 1.6 didn't run it")
        elif not any(d == key or d.startswith(key + "/") for d in differing):
            print(f"note: {key} matches 1.6 in this build")

    print(f"{matched} phases match QuickDraw 3D 1.6, {len(differing) - failures} differ as known, {failures} fail")
    sys.exit(1 if failures else 0)


if __name__ == "__main__":
    main()
