#!/bin/sh
# Load a model at each context size and measure a short decode.
# Usage: ctx-ladder.sh OUTDIR MODEL ["CONTEXTS"] [KV]
set -eu
out=${1:?usage: $0 OUTDIR MODEL [CONTEXTS] [KV]}
model=${2:?usage: $0 OUTDIR MODEL [CONTEXTS] [KV]}
contexts=${3:-"4096 16384 32768 49152 65536 131072"}
kv=${4:-q8_0}
server=${LLAMA_SERVER:-llama-server}
port=${PORT:-8097}
threads=${THREADS:-8}
batch=${BATCH:-512}
ub=${UB:-512}
fa=${FA:-on}
if ! command -v "$server" >/dev/null 2>&1; then
    echo "llama-server not found: $server" >&2
    exit 1
fi
mkdir -p "$out"
base=$(basename "$model" .gguf)
log="$out/ctx-$base-$kv.txt"
: > "$log"
if [ ! -f "$model" ]; then
    echo "skip: $model missing" >> "$log"
    exit 0
fi
vram() {
    if command -v rocm-smi >/dev/null 2>&1; then
        rocm-smi --showmeminfo vram 2>/dev/null |
            awk '/VRAM Total Used Memory/ {print $NF; exit}'
    elif command -v nvidia-smi >/dev/null 2>&1; then
        nvidia-smi --query-gpu=memory.used --format=csv,noheader,nounits 2>/dev/null
    else
        echo "n/a"
    fi
}
for ctx in $contexts; do
    echo "== $base ctx=$ctx kv=$kv fa=$fa" >> "$log"
    srv="$out/server-$base-$ctx-$kv.log"
    "$server" -m "$model" -ngl 99 -fa "$fa" -c "$ctx" -b "$batch" -ub "$ub" \
        -ctk "$kv" -ctv "$kv" -t "$threads" --parallel 1 --jinja --no-webui \
        --host 127.0.0.1 --port "$port" > "$srv" 2>&1 &
    pid=$!
    i=0
    ok=0
    while [ "$i" -lt 180 ]; do
        if curl -sf -m 2 "http://127.0.0.1:$port/health" >/dev/null 2>&1; then
            ok=1
            break
        fi
        kill -0 "$pid" 2>/dev/null || break
        sleep 2
        i=$((i + 1))
    done
    if [ "$ok" = 1 ]; then
        echo "  loaded vram=$(vram)" >> "$log"
        curl -s "http://127.0.0.1:$port/completion" \
            -H 'Content-Type: application/json' \
            -d '{"prompt":"Say OK.","n_predict":16,"temperature":0}' |
            tr ',' '\n' |
            grep -E 'predicted_per_second|prompt_per_second' |
            tr -d ' ' | tr '\n' ' ' >> "$log"
        echo >> "$log"
    else
        echo "  FAILED" >> "$log"
        tail -5 "$srv" >> "$log" 2>/dev/null || true
    fi
    kill -9 "$pid" 2>/dev/null || true
    sleep 4
done
# -> $out/ctx-<model>-<kv>.txt
