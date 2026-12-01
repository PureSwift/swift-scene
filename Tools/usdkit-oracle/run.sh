#!/bin/sh
# Builds Tools/usdkit-oracle with the scenarios in Tests/SceneUSDKitTests/Scenarios against Apple's USDKit (macOS 27 or
# later) and records what they observe in Tests/SceneUSDKitTests/Fixtures/oracle.
set -eu
cd "$(dirname "$0")/../.."
build=${TMPDIR:-/tmp}/usdkit-oracle
mkdir -p "$build"
xcrun swiftc -O -target arm64-apple-macos27 -o "$build/usdkit-oracle" \
    Tools/usdkit-oracle/main.swift Tests/SceneUSDKitTests/Scenarios/*.swift
"$build/usdkit-oracle" Tests/SceneUSDKitTests/Fixtures/oracle
