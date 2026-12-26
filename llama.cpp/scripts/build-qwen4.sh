#!/bin/sh
# Build the Qwen4 branch: upstream llama.cpp 7a4bee9 + sm_60 CUDA graphs + CUDA FlashAttention.
# OpenMP is disabled because libgomp barriers are slow under the FreeBSD Linuxulator.
set -eu

here=$(cd -- "$(dirname -- "$0")/.." && pwd)
target=${1:-$here/build/llama.cpp-qwen4}
commit=7a4bee930df5bf4dac5b7370196a4ce458fef5de

if [ -d "$target/.git" ]; then
    git -C "$target" fetch -q --depth 1 origin "$commit"
    git -C "$target" checkout -q FETCH_HEAD
    git -C "$target" checkout -q -- .
    git -C "$target" clean -qfd
else
    git init -q "$target"
    git -C "$target" remote add origin https://github.com/ggml-org/llama.cpp.git
    git -C "$target" fetch -q --depth 1 origin "$commit"
    git -C "$target" checkout -q FETCH_HEAD
fi

for p in "$here"/patches/qwen4/*.patch; do
    echo "apply $(basename "$p")"
    git -C "$target" apply --whitespace=nowarn "$p"
done

cmake -S "$target" -B "$target/build" -DCMAKE_BUILD_TYPE=Release \
    -DGGML_CUDA=ON -DCMAKE_CUDA_ARCHITECTURES=60 -DGGML_NATIVE=ON \
    -DGGML_OPENMP=OFF -DGGML_CUDA_FA=ON \
    -DGGML_CUDA_FA_QUANTS="q4_0-q4_0;q8_0-q8_0;f16-f16" \
    -DLLAMA_BUILD_UI=OFF -DLLAMA_USE_PREBUILT_UI=OFF -DLLAMA_CURL=OFF \
    -DLLAMA_BUILD_TESTS=OFF
cmake --build "$target/build" -j "$(nproc 2>/dev/null || echo 8)" \
    --target llama-server llama-bench

echo "built: $target/build/bin/llama-server"
