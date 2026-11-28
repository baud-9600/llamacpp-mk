#!/bin/sh
# Untested template: native FreeBSD build with the Vulkan backend.
# There is no ROCm on FreeBSD; see ../README.md for the drm-kmod setup.
set -eu
src=${1:-llama.cpp}
[ -d "$src" ] || git clone https://github.com/ggml-org/llama.cpp "$src"
cmake -S "$src" -B "$src/build" \
    -DGGML_VULKAN=ON \
    -DCMAKE_BUILD_TYPE=Release
cmake --build "$src/build" -j"$(sysctl -n hw.ncpu)"
# -> $src/build/bin/llama-server
