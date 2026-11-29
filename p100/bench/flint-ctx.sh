#!/bin/sh
# Flint context ladder on the P100: IQ3_XXS with q4_0 KV, ub 128.
set -u
LIB=/compat/linux/usr/lib64:/compat/linux/usr/local/cuda-12.6/lib64
UVM=/compat/linux/root/dummy-uvm.so
BIN=/compat/linux/root/llama-ink-proto/build/bin/llama-server
LOG=/root/flint-ctx.txt
PORT=8097

try() {
    model=$1; ctx=$2; kv=$3
    echo "== $(basename "$model") ctx=$ctx kv=$kv" >> "$LOG"
    env LD_LIBRARY_PATH=$LIB LD_PRELOAD=$UVM \
        "$BIN" -m "$model" -ngl 99 -fa on -c "$ctx" -b 256 -ub 128 \
        -ctk "$kv" -ctv "$kv" -t 8 --parallel 1 --jinja --no-webui \
        --host 127.0.0.1 --port $PORT >/root/flint-ctx-$ctx-$kv.log 2>&1 &
    sp=$!
    i=0; ok=0
    while [ $i -lt 120 ]; do
        curl -sf -m 2 http://127.0.0.1:$PORT/health >/dev/null 2>&1 && { ok=1; break; }
        kill -0 "$sp" 2>/dev/null || break
        sleep 2; i=$((i + 1))
    done
    if [ $ok = 1 ]; then
        mem=$(env -u LD_PRELOAD -u LD_LIBRARY_PATH nvidia-smi --query-gpu=memory.used --format=csv,noheader,nounits)
        echo "  loaded vram=${mem}MiB" >> "$LOG"
        curl -s "http://127.0.0.1:$PORT/completion" -H 'Content-Type: application/json' \
            -d '{"prompt":"Say OK.","n_predict":16,"temperature":0}' \
            | tr ',' '\n' | grep -E 'predicted_per_second|prompt_per_second' | tr -d ' ' | tr '\n' ' ' >> "$LOG"
        echo >> "$LOG"
    else
        echo "  FAILED" >> "$LOG"
        tail -3 /root/flint-ctx-$ctx-$kv.log >> "$LOG"
    fi
    kill -9 "$sp" 2>/dev/null
    sleep 4
}

F3=/models/flint-UD-IQ3_XXS.gguf
F2=/models/flint-UD-IQ2_XXS.gguf
try "$F3" 24576 q4_0
try "$F3" 32768 q4_0
try "$F3" 49152 q4_0
try "$F2" 65536 q8_0
try "$F2" 131072 q8_0
echo DONE >> "$LOG"
