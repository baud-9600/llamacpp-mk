# NVIDIA Tesla P100 (GP100, sm_60) with llama.cpp on FreeBSD

Pascal-specific build notes, patches and a working server setup for
llama.cpp on a Tesla P100-PCIE-16GB.

This tree is upstream llama.cpp at `c74c71a6` (2026-11-22) plus the 9 patches
from [prototux/llamacpp-inkling2mini](https://github.com/prototux/llamacpp-inkling2mini)
and one local patch that enables CUDA graphs on sm_60. The same binary serves
Groot, Inkling 2 Mini and Flint from a single models.ini.

The previous stack (sbendhiba v1.0.0 + 79 Pascal patches) is not part of this
repo. It decoded Groot 18 % faster but cannot load Inkling or Flint.

## Measured on the P100

`llama-bench -p 512 -n 128`, 8 threads, 250 W cap, FreeBSD 15.2 jail with the
Linuxulator (Rocky 9 userland, CUDA 12.6.3).

| model | quant | size | context | decode | prefill |
|---|---|---:|---:|---:|---:|
| Groot-19B-A3B | Q4_K_M | 11.1 GB | 262k, q8_0 KV | 35-48 t/s | 615 t/s |
| Inkling 2 Mini | Q4_0 | 13.9 GB | 32k, q4_0 KV | **32 t/s** | 341 t/s |
| Inkling 2 Mini | IQ4_NL | 17.6 GB | 8k, 4 CPU blocks | 3-4 t/s | - |
| Flint 39.8B | IQ3_XXS | 14.5 GB | 48k, q4_0 KV | **37-39 t/s** | 389 t/s |
| Flint 39.8B | IQ2_XXS | 11.9 GB | 128k, q8_0 KV | 31-41 t/s | - |

Long context: Groot needle test passed at 10k, 25k, 30k and 100k tokens with
`-c 262144`; Inkling passed at 15k and 27k with 32k context.

Flint context ladder with 16 GB: IQ3_XXS + `q4_0` KV reaches 24k/32k/48k at
14.22/14.30/14.46 GB and 38.8/37.8/37.4 t/s decode; IQ2_XXS + `q8_0` KV reaches
64k/128k at 12.64/13.73 GB and 31.0/41.2 t/s. The 48k and 128k presets are in
`p100/models.ini`; `Flint-40B:IQ2_XXS-48k` is the controlled pair for the
IQ3/IQ2 quant test. The ladder script is `p100/bench/flint-ctx.sh`. A second
P100 is not needed for context size; it would only buy a larger quant
(IQ4/IQ5) at long context.

## Why this is fast on Pascal

Decode on a P100 is not bandwidth-bound but launch-bound: the GPU sits at 35-45 W
of 250 W. Two things matter:

- **CUDA graphs.** Upstream disables them for compute capability below 7.5.
  The one-line change in `patches/0010-cuda-graphs-sm60.patch` removes that gate
  (the idea is upstream PR #27721, which only enables sm_61). Inkling went from
  9.2 to 32 t/s, Flint from 10.9 to 41 t/s.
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

`p100/models.ini` holds every model and its flags. The router loads one model at
a time (`--models-max 1`) and unloads the previous one on switch.

```sh
llama-server --models-preset /models/models.ini --models-max 1 \
    --jinja --no-webui --host 0.0.0.0 --port 9931
```

`p100/p100_llama` is the rc.d unit, `p100/p100_fanctl` plus `p100/fanctl.sh` drive
the R730 chassis fans from the GPU temperature (10 % at night, day curve, BMC
temperatures included), and `p100/nvidia_gpu_exporter` exposes the GPU metrics on
port 9835.

## Patches

| patch | content |
|---|---|
| `0010-cuda-graphs-sm60.patch` | enable CUDA graphs below Volta (this repo) |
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
- **Flint without graphs**: 10.5 t/s, launch-bound like Inkling.

## Real-world test

Four local models (Groot, Inkling 2 Mini, Flint IQ3, Flint IQ2) are asked to
write a FreeBSD port for the TypeRelay server and package it on a prepared
FreeBSD host. Each gets one hour. Prompt, setup and results:
[real-world-test/](real-world-test/README.md).

## License

The llama.cpp tree keeps its MIT license. The patches carry their upstream
authors as listed in `patches/README.md`.
