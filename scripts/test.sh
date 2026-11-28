#!/bin/zsh
# Runs Swift Testing suites WITHOUT SwiftPM (the Command Line Tools SwiftPM here cannot link manifests,
# and there is no XCTest). Contributors with Xcode can use `swift test` instead.
#
#   scripts/test.sh                                   # every dir under Tests/
#   scripts/test.sh Tests/SquaredAwayCoreTests              # one suite dir
#   scripts/test.sh Tests/SquaredAwayCoreSafetyTests -- --filter Undo   # args after -- go to the test runner
#
# How: SquaredAwayCore is compiled with -enable-testing into a static lib, each test dir is compiled with a
# generated @main that calls Swift Testing's own SwiftPM entry point, and the binary runs. The runner
# accepts the usual `swift test` flags: --filter, --skip, --no-parallel, --verbose, --xunit-output.
# Must run outside any sandbox that blocks xcrun's cache directory.
# Each run builds into its own folder, so several panes can run tests at the same time.
set -uo pipefail
cd "$(dirname "$0")/.."

mkdir -p .build/local/test
OUT=$(mktemp -d .build/local/test/run.XXXXXX)
trap 'rm -rf "$OUT"' EXIT
T=arm64-apple-macosx14.0
# Swift Testing lives in different places with the Command Line Tools and with Xcode.
DEV=$(xcode-select -p 2>/dev/null || echo /Library/Developer/CommandLineTools)
if [[ $DEV == *.app/Contents/Developer ]]; then
  # Xcode layout (not verifiable on the machine this was written on, which has no Xcode).
  FW=$DEV/Platforms/MacOSX.platform/Developer/Library/Frameworks
  LIB=$DEV/Platforms/MacOSX.platform/Developer/usr/lib
  PLUGINS=$DEV/Toolchains/XcodeDefault.xctoolchain/usr/lib/swift/host/plugins/testing
else
  FW=$DEV/Library/Developer/Frameworks
  LIB=$DEV/Library/Developer/usr/lib
  PLUGINS=$DEV/usr/lib/swift/host/plugins/testing
fi

dirs=(); runner_args=()
while (( $# )); do
  if [[ $1 == -- ]]; then shift; runner_args=("$@"); break; fi
  dirs+=("${1%/}"); shift
done
(( ${#dirs} )) || dirs=(Tests/*(/N))

CORE=(Sources/SquaredAwayCore/**/*.swift(N))
swiftc -swift-version 5 -parse-as-library -target $T -Onone -g -enable-testing \
  -module-name SquaredAwayCore -emit-module -emit-module-path $OUT/SquaredAwayCore.swiftmodule \
  -emit-library -static $CORE -o $OUT/libSquaredAwayCore.a || { echo "test.sh: SquaredAwayCore failed to compile"; exit 1; }

cat > $OUT/Runner.swift <<'EOF'
import Testing
@main struct SquaredAwayTestRunner {
    static func main() async { await Testing.__swiftPMEntryPoint() as Never }
}
EOF

failed=()
for dir in $dirs; do
  name=${dir:t}
  srcs=($dir/**/*.swift(N))
  if (( ! ${#srcs} )); then echo "test.sh: $dir has no sources, skipped"; continue; fi
  echo "==> $name"
  if ! swiftc -swift-version 5 -parse-as-library -target $T -Onone -g -module-name $name \
      -plugin-path $PLUGINS -I $OUT -L $OUT -lSquaredAwayCore -F $FW -framework Testing \
      -Xlinker -rpath -Xlinker $FW -Xlinker -rpath -Xlinker $LIB \
      $srcs $OUT/Runner.swift -o $OUT/$name; then
    echo "test.sh: $name failed to compile"; failed+=("$name (compile)"); continue
  fi
  # Compiled outside, run inside Astra's write jail: writes only to a fresh test temp root, .build,
  # ~/.Trash and /dev; no network. It fails closed if sandbox-exec is unavailable (no fallback).
  python3 "$PWD/Tests/SquaredAwayCoreSafetyTests/write_jail.py" -- "$PWD/$OUT/$name" "${runner_args[@]}" || failed+=("$name")
done

if (( ${#failed} )); then echo "test.sh: FAILED: ${(j:, :)failed}"; exit 1; fi
echo "test.sh: all suites passed"
