#!/bin/sh
# Builds Tools/realitykit-oracle with the scenarios in Tests/SceneRealityTests/Scenarios against Apple's RealityKit and
# records what they observe in Tests/SceneRealityTests/Fixtures/oracle.
set -eu
cd "$(dirname "$0")/../.."
build=${TMPDIR:-/tmp}/realitykit-oracle
mkdir -p "$build"
xcrun swiftc -O -swift-version 6 -target arm64-apple-macos15 -o "$build/realitykit-oracle" \
    Tools/realitykit-oracle/main.swift Tests/SceneRealityTests/Scenarios/*.swift
"$build/realitykit-oracle" Tests/SceneRealityTests/Fixtures/oracle
