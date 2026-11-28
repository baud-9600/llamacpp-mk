#!/bin/sh
# Run llama-bench over the MI50 model matrix. Usage: bench-matrix.sh OUTDIR
set -eu
out=${1:?usage: $0 OUTDIR}
bench=${LLAMA_BENCH:-llama-bench}
models_dir=${MODELS_DIR:-/models}
threads=${THREADS:-8}
fa=${FA:-1}
ctk=${CTK:-q8_0}
ctv=${CTV:-q8_0}
mkdir -p "$out"
if ! command -v "$bench" >/dev/null 2>&1; then
    echo "llama-bench not found: $bench" >&2
    exit 1
fi
if ! "$bench" --help 2>&1 | grep -q -- '-ctk'; then
    echo "$bench has no -ctk/-ctv; use a current llama.cpp build" >&2
    exit 1
fi
: > "$out/bench.md"
run() {
    name=$1
    model=$2
    k=$3
    v=$4
    if [ ! -f "$model" ]; then
        echo "## $name" >> "$out/bench.md"
        echo "skip: $model missing" >> "$out/bench.md"
        return
    fi
    echo "## $name, ctk=$k ctv=$v fa=$fa" >> "$out/bench.md"
    "$bench" -m "$model" -p 512 -n 128 -r 3 -ngl 99 -fa "$fa" \
        -ctk "$k" -ctv "$v" -t "$threads" >> "$out/bench.md" 2>&1 || \
        echo "FAILED: $name" >> "$out/bench.md"
}
run "Groot-19B-A3B:Q4_K_M" "$models_dir/Groot-19B-A3B-261023-Q4_K_M.gguf" q8_0 q8_0
run "Inkling-2-Mini:Q4_0" "$models_dir/Inkling-2-Mini-Q4_0.gguf" q4_0 q4_0
run "Flint-40B:IQ3_XXS" "$models_dir/flint-UD-IQ3_XXS.gguf" q8_0 q8_0
run "Flint-40B:IQ2_XXS" "$models_dir/flint-UD-IQ2_XXS.gguf" q8_0 q8_0
if [ -n "${FLINT_IQ4:-}" ]; then
    run "Flint-40B:IQ4_XXS" "$FLINT_IQ4" q8_0 q8_0
fi
if [ -n "${FLINT_Q4KM:-}" ]; then
    run "Flint-40B:Q4_K_M" "$FLINT_Q4KM" q8_0 q8_0
fi
# -> $out/bench.md
