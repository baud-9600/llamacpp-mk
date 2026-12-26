#!/bin/sh
# Build the Strata Inkling 2 Mini sm_60 engine from the P100 source snapshot.
set -eu
here=$(cd -- "$(dirname -- "$0")/.." && pwd)
src=${1:-/usr/local/share/strata/engine/qwen4/engine}
build=${2:-$here/build/strata-inkling-sm60}
export PATH=/compat/linux/usr/bin:/compat/linux/usr/local/cuda-12.6/bin:/usr/bin:/bin
export LD_LIBRARY_PATH=/compat/linux/usr/lib64:/compat/linux/usr/local/cuda-12.6/lib64
export CUDA_HOME=/compat/linux/usr/local/cuda-12.6
export CC=/compat/linux/usr/bin/gcc CXX=/compat/linux/usr/bin/g++

cmake -S "$src" -B "$build" -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_CUDA_ARCHITECTURES=60 \
    -DCMAKE_CUDA_COMPILER=/compat/linux/usr/local/cuda-12.6/bin/nvcc \
    -DSTRATA_EXPERIMENTAL_SM60=ON -DSTRATA_ENABLE_CUDA=ON \
    -DSTRATA_BUILD_TESTS=OFF -DSTRATA_BUILD_INKLING=ON \
    -DSTRATA_BUILD_INKLING2=ON
cmake --build "$build" --target strata-inkling -j "$(nproc 2>/dev/null || echo 8)"
echo "built: $build/src/inkling2/strata-inkling"
