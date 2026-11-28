#!/bin/zsh
# Local build WITHOUT SwiftPM: the Command Line Tools SwiftPM on this Mac cannot link package manifests,
# and there is no XCTest here (Swift Testing only). Contributors with Xcode can use `swift build` / `swift test`.
# Builds SquaredAwayCore as a module + static lib, then the SquaredAway executable. Output: .build/local/
# Release build: no -enable-testing (SR-H1). scripts/test.sh compiles its own testable copy.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=.build/local; mkdir -p $OUT
T=arm64-apple-macosx14.0
CORE=(Sources/SquaredAwayCore/*.swift(N))
APP=(Sources/SquaredAwayFiles/*.swift(N) Sources/SquaredAwayFiles/**/*.swift(N))
swiftc -swift-version 5 -parse-as-library -target $T -O \
  -module-name SquaredAwayCore -emit-module -emit-module-path $OUT/SquaredAwayCore.swiftmodule \
  -emit-library -static $CORE -o $OUT/libSquaredAwayCore.a
swiftc -swift-version 5 -parse-as-library -target $T -O -I $OUT -L $OUT -lSquaredAwayCore ${(u)APP} -o $OUT/SquaredAwayFiles
echo "built $OUT/SquaredAwayFiles"
