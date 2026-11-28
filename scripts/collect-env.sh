#!/bin/sh
# Collect the environment for a benchmark run. Usage: collect-env.sh OUTDIR
set -eu
out=${1:?usage: $0 OUTDIR}
root=$(cd -- "$(dirname -- "$0")/.." && pwd)
bench=${LLAMA_BENCH:-llama-bench}
server=${LLAMA_SERVER:-llama-server}
mkdir -p "$out"
{
    date
    uname -a
    echo "--- repo ---"
    git -C "$root" rev-parse HEAD 2>/dev/null || true
    echo "--- llama ---"
    command -v "$bench" >/dev/null 2>&1 && "$bench" --version 2>&1 || true
    command -v "$server" >/dev/null 2>&1 && "$server" --version 2>&1 || true
    echo "--- rocm ---"
    if command -v rocm-smi >/dev/null 2>&1; then
        rocm-smi --showdriverversion 2>&1 || true
        rocm-smi --showtemp --showpower --showclocks 2>&1 || true
        rocm-smi --showmeminfo vram 2>&1 || true
    fi
    echo "--- vulkan ---"
    command -v vulkaninfo >/dev/null 2>&1 && vulkaninfo --summary 2>&1 || true
    echo "--- opencl ---"
    command -v clinfo >/dev/null 2>&1 && clinfo -l 2>&1 || true
    echo "--- kernel ---"
    dmesg 2>/dev/null | grep -i amdgpu | tail -20 || true
} > "$out/env.txt" 2>&1
# -> $out/env.txt
