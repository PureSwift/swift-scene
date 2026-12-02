#!/bin/sh
# Regenerates every OpenUSD-written fixture and reference in Tests/SceneUSDTests/Fixtures (and SceneUSDKit's
# references of how OpenUSD reads layers and composes, authors, flattens and packages stages and defines schemas, in
# Tests/SceneUSDKitTests/Fixtures, and its schema definitions, in Sources/SceneUSDKit/UsdSchemaDefinitions.swift) with
# OpenUSD's Python API (Tests/SceneUSDTests/Fixtures/requirements.txt), from the USD Working Group samples in the
# given directory (Tools/fetch-usd-wg-assets.sh fetches them):
#
#     python3 -m pip install -r Tests/SceneUSDTests/Fixtures/requirements.txt
#     Tools/generate-usd-references.sh <directory>
#
# CI runs it and fails if anything checked in differs. PYTHON chooses the interpreter (python3 by default).
set -eu

[ $# -eq 1 ] || { echo "usage: $0 <usd-wg-assets directory>" >&2; exit 64; }
assets=$(cd "$1" && pwd)
python=${PYTHON:-python3}
# No bytecode caches beside the fixtures, which the tests bundle.
export PYTHONDONTWRITEBYTECODE=1
cd "$(dirname "$0")/../Tests/SceneUSDTests/Fixtures"
for script in generate-animation.py generate-composition.py generate-breadth.py generate-hardening.py; do
    "$python" "$script"
done
"$python" generate-usd-wg-reference.py "$assets"
"$python" ../../SceneUSDKitTests/Fixtures/generate-sdf-reference.py
"$python" ../../SceneUSDKitTests/Fixtures/generate-stage-reference.py
"$python" ../../SceneUSDKitTests/Fixtures/generate-authoring-reference.py
"$python" ../../SceneUSDKitTests/Fixtures/generate-export-reference.py
"$python" ../../SceneUSDKitTests/Fixtures/generate-schema-reference.py
"$python" ../../../Tools/generate-usd-schemas.py
