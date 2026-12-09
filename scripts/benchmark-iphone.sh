#!/bin/bash
set -euo pipefail

if [[ $# -lt 2 || $# -gt 3 ]]; then
    echo "Usage: bash scripts/benchmark-iphone.sh DEVICE_UDID DEVELOPMENT_TEAM [MODEL_ID|all]" >&2
    exit 2
fi

cd "$(dirname "$0")/.."
results="$(mktemp -d "${TMPDIR:-/tmp}/konspekt-benchmark.XXXXXX")"
echo "Results: $results"
TEST_RUNNER_KONSPEKT_BENCH_MODEL="${3:-mlx-community/Qwen3-1.7B-4bit}" \
xcodebuild test -project Konspekt.xcodeproj -scheme Konspekt -configuration Release \
    -destination "platform=iOS,id=$1" -parallel-testing-enabled NO \
    -skipMacroValidation \
    -only-testing:KonspektTests/LocalModelTests/testPhysicalDeviceBenchmark \
    -resultBundlePath "$results/Benchmark.xcresult" \
    -allowProvisioningUpdates "DEVELOPMENT_TEAM=$2" CODE_SIGN_STYLE=Automatic ENABLE_TESTABILITY=YES \
    2>&1 | tee "$results/Benchmark.log"
