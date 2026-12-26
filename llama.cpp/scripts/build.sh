#!/bin/sh
# Build the P100 stack out of the patches in this repo.
#
#   ./scripts/build.sh            # into ./llama.cpp, CUDA arch 60
#   ./scripts/build.sh /path/to/llama.cpp
#
# Needs git, cmake, a CUDA 12.x toolkit (13.0 dropped sm_60) and gcc <= 14.
set -eu

here=$(cd -- "$(dirname -- "$0")/.." && pwd)
target=${1:-$here/build/llama.cpp}
commit=c74c71a6f7a0b06df30f979520e5d9a86a4d60ad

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

for p in "$here"/patches/*.patch; do
    echo "apply $(basename "$p")"
    git -C "$target" apply --whitespace=nowarn "$p"
done

cmake -S "$target" -B "$target/build" -DCMAKE_BUILD_TYPE=Release \
    -DGGML_CUDA=ON -DCMAKE_CUDA_ARCHITECTURES=60 -DGGML_NATIVE=ON \
    -DLLAMA_BUILD_UI=OFF -DLLAMA_USE_PREBUILT_UI=OFF -DLLAMA_CURL=OFF \
    -DLLAMA_BUILD_TESTS=OFF
cmake --build "$target/build" -j "$(nproc 2>/dev/null || echo 8)"

echo "built: $target/build/bin/llama-server"
