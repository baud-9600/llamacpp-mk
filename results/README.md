# MI50 benchmark results

Copy this file to `results/YYYY-MM-DD-<host>.md` and fill the blanks. Keep the
P100 rows as the baseline; add one MI50 column per backend.

## Environment

| Field | Value |
|---|---|
| Host | |
| OS / kernel | |
| GPU | MI50 32 GB, `gfx906` |
| Driver | |
| ROCm / Mesa | |
| llama.cpp commit | |
| Build | `-DGGML_HIP=ON -DAMDGPU_TARGETS=gfx906` or `-DGGML_VULKAN=ON` |
| Clocks | core / HBM, MHz |
| Power limit | W |
| Ambient / GPU temp | °C |

## llama-bench

`llama-bench -p 512 -n 128 -r 3 -ngl 99 -fa 1`, one model at a time.

| Model | Quant | KV | P100 pp512 / tg128 | MI50 pp512 / tg128 | VRAM | Notes |
|---|---|---|---:|---:|---:|---|
| Groot-19B-A3B | Q4_K_M | `q8_0` | 615 / 35-48 | | | 262k |
| Inkling 2 Mini | Q4_0 | `q4_0` | 341 / 32 | | | 32k |
| Flint 39.8B | IQ3_XXS | `q8_0` | 389 / 41 | | | 16k |
| Flint 39.8B | IQ2_XXS | `q8_0` | - / 41.2 | | | 128k |
| Flint 39.8B | IQ4_XXS | `q8_0` | does not fit | | | 128k |

## Context ladder

`llama-server` at each context, 16-token completion, `-fa on`.

| Model | Context | KV | VRAM | Decode t/s | Load time | Notes |
|---|---:|---|---:|---:|---:|---|
| Groot | 4k | `q8_0` | | | | |
| Groot | 262k | `q8_0` | | | | |
| Flint IQ3 | 16k | `q4_0` | | | | |
| Flint IQ3 | 48k | `q4_0` | | | | P100: 37.4 t/s, 14.46 GB |
| Flint IQ3 | 128k | `q8_0` | | | | |
| Flint IQ2 | 128k | `q8_0` | | | | P100: 41.2 t/s, 13.73 GB |

## Flint fit

| Configuration | P100 16 GB | MI50 32 GB |
|---|---|---|
| IQ3 48k, `q4_0` | fits | fits |
| IQ3 128k, `q8_0` | ~16.3 GB, no | fits |
| IQ2 128k, `q8_0` | fits | fits |
| IQ4 128k, `q8_0` | ~22 GB, no | fits |

## Verdict

- Does the MI50 beat the P100 on Flint decode, prefill, and 128k quality?
- Which backend was used, and what failed?
- What is the measured power and temperature at 300 W?

## License

MIT, same as `llamacpp-mk`.
