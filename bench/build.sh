#!/bin/bash
# Build optimized objects in .build/bench (never the dev app's .build) and link
# bench/Bench.swift against them, as Tests/run-exports.sh does for checks.
# Usage: bash bench/build.sh   then   BETTERSHOT_TESTING=1 .build/bench/Bench <scenario> <out-dir>
set -euo pipefail
cd "$(dirname "$0")/.."
derived="${BETTERSHOT_BENCH_DERIVED_DATA:-.build/bench}"
arch="$(uname -m)"
xcodegen generate --quiet
xcodebuild -project BetterShot.xcodeproj -scheme BetterShot -configuration Release \
    -derivedDataPath "$derived" CODE_SIGNING_ALLOWED=NO ENABLE_TESTABILITY=YES \
    SWIFT_COMPILATION_MODE=incremental build 2>&1 | tail -3
objects=()
for object in "$derived"/Build/Intermediates.noindex/BetterShot.build/Release/BetterShot.build/Objects-normal/"$arch"/*.o; do
    [[ "$object" == */BetterShotApp.o ]] || objects+=("$object")
done
swiftc -O -parse-as-library -module-name Bench -module-cache-path "$derived/BenchModules" \
    -I "$derived/Build/Products/Release" bench/Bench.swift \
    "${objects[@]}" "$derived/Build/Products/Release/DockProgress.o" -o "$derived/Bench"
echo "==> $derived/Bench"
