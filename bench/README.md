# MI50 benchmark kit for llama.cpp

Scripts and router presets to reproduce the P100 tables on a 32 GB MI50.
Linux ROCm and FreeBSD Vulkan are both supported; the backend is whatever
`llama-bench` and `llama-server` in `PATH` were built with.

Not run yet. There is no MI50 in this repository; the expected values are in the
main README and the tables here are the matrix to fill.

## Hardware

- MI50 32 GB, `gfx906`, 300 W, passive; `rocm-smi` on Linux, `vulkaninfo` on
  FreeBSD.
- 32 GB fits Groot 262k with `q8_0` KV and Flint IQ4 at 128k; the 16 GB P100
  does not.
- FreeBSD has no ROCm; use the Vulkan build. Linux can use ROCm 5.7/community
  or Vulkan.

## Matrix

| Model | Quant | Size | Contexts | KV |
|---|---|---:|---|---|
| Groot-19B-A3B | Q4_K_M | 11.1 GB | 4k, 16k, 64k, 128k, 262k | `q8_0` |
| Inkling 2 Mini | Q4_0 | 13.9 GB | 4k, 16k, 32k | `q4_0` |
| Flint 39.8B | IQ3_XXS | 14.5 GB | 16k, 48k, 64k, 128k | `q4_0`, `q8_0` |
| Flint 39.8B | IQ2_XXS | 11.9 GB | 64k, 128k | `q8_0` |
| Flint 39.8B | IQ4_XXS | ~20 GB | 48k, 128k | `q8_0` |

`llama-bench` uses `-p 512 -n 128 -r 3 -ngl 99 -fa 1`; the context ladder uses
`llama-server` and a short completion so VRAM and load failures are visible.

## Run

```sh
export LLAMA_BENCH=/path/to/llama.cpp/build/bin/llama-bench
export LLAMA_SERVER=/path/to/llama.cpp/build/bin/llama-server
export MODELS_DIR=/models
./scripts/bench-all.sh
# -> results/2026-..-mi50/{env.txt,bench.md,ctx-*.txt}
```

Individual pieces:

```sh
./scripts/collect-env.sh results/run1
./scripts/bench-matrix.sh results/run1
./scripts/ctx-ladder.sh results/run1 \
    /models/flint-UD-IQ3_XXS.gguf "16384 49152 131072" q8_0
# -> results/run1/ctx-flint-UD-IQ3_XXS-q8_0.txt
```

On FreeBSD set `FA=off` if `-fa on` fails; `vram` is `n/a` because there is no
`rocm-smi`. On Linux record `rocm-smi --showclocks --showtemp --showpower`
before and after the run.

The optional `FLINT_IQ4` and `FLINT_Q4KM` variables add the larger Flint quants
to the `llama-bench` matrix:

```sh
FLINT_IQ4=/models/flint-UD-IQ4_XXS.gguf ./scripts/bench-matrix.sh results/run1
```

## Results

Copy `results/README.md` to `results/<date>-<host>.md` and fill the tables.
Record the driver/ROCm/Mesa version, the git commit, clocks, temperatures,
power, VRAM, failures and the exact command.

## Status

- Untested: no MI50 hardware.
- Linux: ROCm 10 does not support `gfx906`; ROCm 5.7 is the last full release.
  Community builds and Vulkan are the fallbacks.
- FreeBSD: Vulkan only. The four-card enumeration patch in the main README is
  needed on hosts with an ASPEED VGA adapter.
- Vulkan has no matrix-core path on `gfx906`; the ROCm fork numbers do not
  transfer.
- The MI50 is passive and 300 W; do not run it without a fan shroud and
  airflow.

## License

MIT, same as `llamacpp-mk`.
