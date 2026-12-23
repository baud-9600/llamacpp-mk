# NVIDIA Tesla P100 (GP100, sm_60) with llama.cpp on FreeBSD

Pascal-specific build notes, patches and a working server setup for
llama.cpp on a Tesla P100-PCIE-16GB.

This tree is upstream llama.cpp at `c74c71a6` (2026-11-22) plus the 9 patches
from [prototux/llamacpp-inkling2mini](https://github.com/prototux/llamacpp-inkling2mini)
and one local patch that enables CUDA graphs on sm_60. This branch serves
Groot on the base build and Qwen4, Groot and Metis Hybrid 27B on its own:
upstream `7a4bee9` with the sm_60 CUDA-graphs change and full CUDA
FlashAttention for q4_0, q8_0 and f16 KV (`scripts/build-qwen4.sh`),
OpenMP disabled.

The previous stack (sbendhiba v1.0.0 + 79 Pascal patches) is not part of this
repo. It decoded Groot 18 % faster but cannot load Inkling or Flint.

## Branches

The repo keeps one branch per model: each branch adds the model's presets
to `p100/models.ini` and its measurements to the README. The build (the
pinned upstream commit plus `patches/`) is shared; `p100-qwen4` adds its
own `7a4bee9` build on top.

| branch | serves |
|---|---|
| `p100-groot` | Groot 19B-A3B (default branch) |
| `p100-inkling` | Groot, Inkling 2 Mini |
| `p100-flint` | Groot, Flint 39.8B |
| `p100-bienenelfe` | Groot, Bienenelfe Mini and 1.1 |
| `p100-nemochonk` | Groot, Mistral 5 Nano (NemoChonk) |
| `p100-qwen4` | Groot, Qwen4-35B-A3B, Metis Hybrid 27B |
| `mi50-mk` | AMD MI50 (32 GB) research notes, untested |

## Measured on the P100

`llama-bench -p 512 -n 128`, 8 threads, 250 W cap, FreeBSD 15.2 jail with the
Linuxulator (Rocky 9 userland, CUDA 12.6.3).

| model | quant | size | context | decode | prefill |
|---|---|---:|---:|---:|---:|
| Groot-19B-A3B | Q4_K_M | 11.1 GB | 262k, q8_0 KV | 40.6 t/s | 587 t/s |
| Qwen4-35B-A3B | IQ4_XS, PLE Q2_0 | 24.5 GiB | 16k, 12 CPU MoE, ub 512 | 0.44-8.9 t/s | 253-450 t/s |
| Metis Hybrid 27B | UD-Q2_K_XL + LoRA | 9.3 GiB | 262k, q4_0 KV | 9.6 t/s | 9-14 t/s (short prompts) |

Long context: Groot needle test passed at 10k, 25k, 30k and 100k tokens with
`-c 262144`.

## Qwen4-35B-A3B

`Qwen4-35B-A3B` (`qwen4exp`, 56.38 B total, 3 B active, 40 blocks, 256 experts,
8 used) uses the 26.3 GB `qwen4-35b-a3b-ple-q2_0.gguf` quant. The 5.5 GB
`per_layer_token_embd` table and 12 of 40 expert blocks stay on the CPU; the
remaining weights use about 14.2 GiB VRAM at 16k context. The served router
uses `scripts/build-qwen4.sh` (upstream `7a4bee9`, CUDA arch 60,
`GGML_OPENMP=OFF`, `GGML_CUDA_FA=ON` with q4_0/q8_0/f16 KV, sm_60 CUDA
graphs) and launches with `GGML_CUDA_GRAPH_CHUNK_SIZE=0`:

```sh
GGML_CUDA_GRAPH_CHUNK_SIZE=0 llama-server \
    -m /models/qwen4-p100/qwen4-35b-a3b-ple-q2_0.gguf \
    -ngl 99 --n-cpu-moe 12 -ot per_layer_token_embd=CPU \
    -lm none -lzm off -fa off -b 1024 -ub 512 -c 16384 -np 1 -t 8 \
    --host 0.0.0.0 --port 9931
```

Re-measured on 2026-12-22 on srv01 (host process, 8 threads, 48 logical CPUs
visible), the router answered `"P100 Qwen4 OK"` and `"Qwen4 works."` through
OpenCode:

```
decode:      8.4-8.9 t/s (16k context, 12 CPU MoE, ub 512)
prompt eval: 340-450 t/s (2.2k-12k token prompts)
VRAM:        15,063 MiB at load, 16,006 MiB stable after 10 prompts up to 12k
```

The original `--n-cpu-moe 11 -b 2048 -ub 1024 -c 16384` preset passed short
prompts but crashed with `CUDA error: out of memory` in `cudaGraphInstantiate`
when OpenCode sent several variable-length prompts within the 10 s CUDA-graph
cache window. The default chunked CUDA graph cache grew VRAM from 15.0 to
16.25 GiB and then failed. Moving to `-ub 512`, freeing one more CPU MoE layer,
and capturing each graph as one chunk (`GGML_CUDA_GRAPH_CHUNK_SIZE=0`) keeps
VRAM flat at 16,006 MiB across 10 prompts (2k-12k tokens) and leaves about
378 MiB free.

Decode is CPU-MoE-bound on this host: `nvidia-smi` showed 22-23 % GPU
utilization and the process used 8-10 cores at 1.6-1.8 GHz. Pinning to one
NUMA node hurt (7.3-7.4 t/s), `-t 24` regressed to 5.7 t/s, `-t 1` fell to
2.9 t/s, and `-t 8`/`-t 12` were equal. OpenMP on/off made no material
difference; `--no-host` and `GGML_CUDA_NO_PINNED=1` were neutral. On the loaded
host, running the same router inside the 8-logical-CPU jail cpuset gave only
0.6 t/s, so the 9931 router currently runs as a host process. Widen the jail or
keep the host placement for this model.

The reference LUT build from `/compat/linux/root/qwen4-p100` (O3, CUDA graphs
enabled, `GGML_CUDA_NO_SM60_LUT_Q4K=1` mandatory) measured 9.5-10.1 t/s raw at
its 8k-context config, vs 8.6-9.4 t/s from the master build. The 5-10 % gap did
not justify a second binary that cannot serve the other router models, so the
branch keeps master. The old jail-only `-t 4` run measured 4.05 t/s (`tg16`
5.26 t/s); the larger figure comes from host CPU placement and 8 threads, not
the LUT patches.

## Metis Hybrid 27B

Metis Hybrid 27B (GreenPT) is a rank-16 PEFT LoRA adapter on
`Qwen/Qwen3.8-27B` (arch `qwen35`, 65 blocks, 262k context). The adapter was
converted to a 159 MB GGUF LoRA with llama.cpp `convert_lora_to_gguf.py` at
`7a4bee9` after skipping the three trained token-adapter rows (only needed
for the separate pointer decision head; they do not affect chat). The base is
`/catalogue/Qwen3.8-27B-UD-Q2_K_XL.gguf` (9.95 GB) and the adapter is
`/catalogue/metis-hybrid-27b-lora.gguf`.

```sh
llama-server -m /catalogue/Qwen3.8-27B-UD-Q2_K_XL.gguf \
    --lora /catalogue/metis-hybrid-27b-lora.gguf \
    -ngl 99 -c 262144 -ctk q4_0 -ctv q4_0 -fa on \
    -b 2048 -ub 512 -t 8 -np 1 -lm none -lzm off \
    --host 0.0.0.0 --port 9931
```

Measured on 2026-12-23 on srv01 (8 threads, 262k context, 14.7-15.8 GiB VRAM):

```
decode:      9.57 t/s (35-token answer)
prompt eval: 8.7 t/s (39-token prompt); 14.2 t/s (57-token prompt)
VRAM:        14,652 MiB via the router
```

`-fa on` is required for quantized V cache; the scheduler reports
`Flash Attention over K/V rows is not supported, set to disabled` for this
hybrid model and falls back to plain attention. The router preset uses
`lora = /catalogue/metis-hybrid-27b-lora.gguf` and answers basic math
(`17*23` -> `391`).

## Why this is fast on Pascal

Decode on a P100 is not bandwidth-bound but launch-bound: the GPU sits at 35-45 W
of 250 W. Two things matter:

- **CUDA graphs.** Upstream disables them for compute capability below 7.5.
  The one-line change in `patches/0010-cuda-graphs-sm60.patch` removes that gate
  (the idea is upstream PR #27721, which only enables sm_61). With the gate
  removed, Inkling went from 9.2 to 32 t/s and Flint from 10.9 to 41 t/s
  (see p100-inkling and p100-flint).
- **Fused Inkling glue kernels** from prototux patch 0003 (realugbun's work) and
  patch 0007 (maskless attention, q4 KV).

MTP is not worth it on the P100 after that: the draft head costs more than it
saves (acceptance 0.66 for Groot, 0.48 at n=4).

## Quick start (FreeBSD jail)

The host is FreeBSD 15.2; the P100 is attached to the host driver, the jail runs
a Rocky 9 userland through the Linuxulator.

```sh
pkg install nvidia-driver-580        # host, matches the kernel module
# jail devfs rules: unhide nvidia*, nvidiactl, dri*, ipmi*
```

Jail fstab:

```
devfs	/compat/linux/dev	devfs	rw,ruleset=61446	0	0
linprocfs	/compat/linux/proc	linprocfs	rw	0	0
tmpfs	/compat/linux/tmp	tmpfs	rw,mode=1777	0	0
```

Build inside the jail:

```sh
git clone https://github.com/baud-9600/llamacpp-mk
cd llamacpp-mk
./scripts/build.sh          # fetches upstream c74c71a6, applies patches/, builds
# -> llama.cpp/build/bin/llama-server
```

The repo holds only the patches, the build script and the jail units: no
llama.cpp source tree. `scripts/build.sh` fetches the pinned upstream commit and
applies everything in `patches/`.

CUDA 12.x is required: CUDA 13.0 removed offline compilation for compute
capabilities below 7.5, and driver branch 580 is the last one that supports
Pascal (LTS through 2028).

The Linux CUDA userland needs the `dummy-uvm.so` shim (UVM does not exist in the
FreeBSD driver); `LD_PRELOAD` it for every run.

## Server setup

`p100/models.ini` holds the model preset and its flags. The router loads one model at
a time (`--models-max 1`) and unloads the previous one on switch.

```sh
GGML_CUDA_GRAPH_CHUNK_SIZE=0 llama-server --models-preset /models/models.ini \
    --models-max 1 --jinja --no-webui --host 0.0.0.0 --port 9931
```

`p100/p100_llama` is the rc.d unit and `p100/nvidia_gpu_exporter` exposes the GPU
metrics on port 9835. The jail now uses the adapted Dell R730 fan controller and
dashboard from [baud-9600/Dell-r730-GPU-Temp](https://github.com/baud-9600/Dell-r730-GPU-Temp)
with local IPMI (`/dev/ipmi0`, no iDRAC network), 20-50 % chassis duty curve,
SQLite history and a Flask dashboard on port 8090. `p100/fanctl.sh` remains as the
earlier lightweight night-aware controller (night idle 10 %, 25 % under GPU load,
max 50 % when warm).

## Patches

| patch | content |
|---|---|
| `0010-cuda-graphs-sm60.patch` | enable CUDA graphs below Volta (this repo) |
| `0011-qwen4-tokenizer-pre-type.patch` | map the Qwen4 tokenizer pre-type to Qwen 3.5 with `ignore_merges` (this repo) |
| `patches/qwen4/0001-cuda-graphs-sm60.patch` | enable sm_60 CUDA graphs on the 7a4bee9 tree |
| 0001 prototux | CUDA flash attention with Inkling's indexed relative-position bias |
| 0002, 0006 | DSpark speculative decoding for Inkling |
| 0003 | fused Inkling glue kernels (realugbun) |
| 0004 | position bias in prefill, q8_0 KV read in place |
| 0005 | loop-KV sharing (off by default) |
| 0007 | maskless attention, q4 KV, GQA decode |
| 0008 | multi-stream decode inside the CUDA graph |
| 0009 | thinking-off answer path |

## What did not work

- **sbendhiba v1.0.0 + 79** (separate tree): 45.7 t/s Groot decode, 1056 t/s
  prefill, but no Inkling/Flint support.
- **sacroferno no-DP4A** (b12098): 56 t/s decode with pre-Volta graphs, 606
  prefill. Ported onto the sbendhiba tree: builds, but no gain over its own
  `MOE_SMALL` kernel.
- **Mrinohk Qwen3.6 patches**: 16-17 t/s on Groot; their persistent kernels are
  cut for the 48-layer Qwen3.6 layout.
- **Two P100s**: only useful for models that do not fit one card; Groot already
  fits and does not get faster.

## License

The llama.cpp tree keeps its MIT license. The patches carry their upstream
authors as listed in `patches/README.md`.
