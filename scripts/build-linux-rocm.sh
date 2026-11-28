#!/bin/sh
# Untested template: upstream llama.cpp with the gfx906 HIP backend.
# ROCm 5.7 is the last release with full gfx906 support; newer ROCm needs a
# community build. See ../README.md.
set -eu
src=${1:-llama.cpp}
[ -d "$src" ] || git clone https://github.com/ggml-org/llama.cpp "$src"
cmake -S "$src" -B "$src/build" \
    -DGGML_HIP=ON \
    -DAMDGPU_TARGETS=gfx906 \
    -DCMAKE_BUILD_TYPE=Release
cmake --build "$src/build" -j"$(nproc)"
# -> $src/build/bin/llama-server
