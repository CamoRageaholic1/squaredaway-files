#!/bin/zsh
# Isolated AppModel regression runner. All production sources are compiled read-only.
# View collaborators and the engine are controlled test doubles; this is not a GUI smoke test.
set -euo pipefail
ROOT=${0:A:h:h:h}
OUT="$ROOT/.build/local/astra-app-model"
mkdir -p "$OUT"
CLT=/Library/Developer/CommandLineTools
FW="$CLT/Library/Developer/Frameworks"
# AppModel uses only the public contract. Keep this runner usable while other panes edit engine internals.
CORE=("$ROOT/Sources/ArborCore/API.swift")
swiftc -swift-version 5 -parse-as-library -target arm64-apple-macosx14.0 -Onone -enable-testing \
  -module-name ArborCore -emit-module -emit-module-path "$OUT/ArborCore.swiftmodule" \
  -emit-library -static $CORE -o "$OUT/libArborCore.a"
cat > "$OUT/Runner.swift" <<'EOF'
import Testing
@main struct ModelSafetyRunner {
    static func main() async { await Testing.__swiftPMEntryPoint() as Never }
}
EOF
swiftc -swift-version 5 -parse-as-library -target arm64-apple-macosx14.0 -DARBOR_APP_SAFETY \
  -plugin-path "$CLT/usr/lib/swift/host/plugins/testing" \
  -I "$OUT" -L "$OUT" -lArborCore -F "$FW" -framework Testing \
  -Xlinker -rpath -Xlinker "$FW" -Xlinker -rpath -Xlinker "$CLT/Library/Developer/usr/lib" \
  "$ROOT/Sources/Arbor/Model/AppModel.swift" "$ROOT/Sources/Arbor/Model/RuleDrafts.swift" \
  "$ROOT/Tests/ArborCoreSafetyTests/AppModelHarness.swift" "$OUT/Runner.swift" \
  -o "$OUT/AppModelSafetyTests"
python3 "$ROOT/Tests/ArborCoreSafetyTests/write_jail.py" -- "$OUT/AppModelSafetyTests" "$@"
