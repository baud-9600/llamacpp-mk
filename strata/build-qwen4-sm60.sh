#!/bin/sh
# Build the Strata qwen4 sm_60 engine from the P100 source snapshot.
set -eu
here=$(cd -- "$(dirname -- "$0")/.." && pwd)
src=${1:-/usr/local/share/strata/engine/qwen4}
build=${2:-$here/build/strata-q4lite-sm60}

cmake -S "$src/engine" -B "$build" -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_CUDA_ARCHITECTURES=60 -DSTRATA_EXPERIMENTAL_SM60=ON \
    -DSTRATA_GEOMETRY=q4_lite
cmake --build "$build" -j "$(nproc 2>/dev/null || echo 8)" --target strata
echo "built: $build/strata"
