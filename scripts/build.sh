#!/bin/zsh
# Local build WITHOUT SwiftPM: the Command Line Tools SwiftPM on this Mac cannot link package manifests,
# and there is no XCTest here (Swift Testing only). Contributors with Xcode can use `swift build` / `swift test`.
# Builds ArborCore as a module + static lib, then the Arbor executable. Output: .build/local/
# Release build: no -enable-testing (SR-H1). scripts/test.sh compiles its own testable copy.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=.build/local; mkdir -p $OUT
T=arm64-apple-macosx14.0
CORE=(Sources/ArborCore/*.swift(N))
APP=(Sources/Arbor/*.swift(N) Sources/Arbor/**/*.swift(N))
swiftc -swift-version 5 -parse-as-library -target $T -O \
  -module-name ArborCore -emit-module -emit-module-path $OUT/ArborCore.swiftmodule \
  -emit-library -static $CORE -o $OUT/libArborCore.a
swiftc -swift-version 5 -parse-as-library -target $T -O -I $OUT -L $OUT -lArborCore ${(u)APP} -o $OUT/Arbor
echo "built $OUT/Arbor"
