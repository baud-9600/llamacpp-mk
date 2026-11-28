#!/bin/sh
# Run the MI50 benchmark set. Usage: bench-all.sh [OUTDIR]
set -eu
root=$(cd -- "$(dirname -- "$0")/.." && pwd)
out=${1:-"$root/results/$(date +%F)-mi50"}
models=${MODELS_DIR:-/models}
mkdir -p "$out"
"$root/scripts/collect-env.sh" "$out"
"$root/scripts/bench-matrix.sh" "$out"
"$root/scripts/ctx-ladder.sh" "$out" \
    "$models/Groot-19B-A3B-261023-Q4_K_M.gguf" \
    "4096 16384 65536 131072 262144" q8_0
"$root/scripts/ctx-ladder.sh" "$out" \
    "$models/Inkling-2-Mini-Q4_0.gguf" "4096 16384 32768" q4_0
"$root/scripts/ctx-ladder.sh" "$out" \
    "$models/flint-UD-IQ3_XXS.gguf" "16384 49152 65536 131072" q8_0
"$root/scripts/ctx-ladder.sh" "$out" \
    "$models/flint-UD-IQ3_XXS.gguf" "16384 32768 49152" q4_0
"$root/scripts/ctx-ladder.sh" "$out" \
    "$models/flint-UD-IQ2_XXS.gguf" "65536 131072" q8_0
# -> $out/{env.txt,bench.md,ctx-*.txt}
