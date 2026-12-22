# AMD Instinct MI50 (gfx906) with llama.cpp on Linux and FreeBSD

Research notes on the 32 GB MI50 for llama.cpp: what the gfx906 forks change,
what works on FreeBSD, and how the card compares with the P100. The card is cheap
(€250-800 used, median around €630 in November 2026) and has 32 GB of HBM2 at
1 TB/s. The problem is not the silicon, it is the software: ROCm dropped gfx906
and FreeBSD has no ROCm at all.

This is a research note, not a tested build. There is no MI50 in this
repository, no MI50 source tree and no MI50 binary. The numbers below are from
the cited community reports and were not reproduced here. The P100 column is
from `p100-groot` in this repository and from a separate October 2026 llama.cpp
run.

Branch `mi50-mk`, 2026-11-28. Not a fork of llama.cpp. The gfx906 forks are
external and not vendored; each carries its own license and authorship.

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
| `p100-qwen4` | Groot, Qwen4-35B-A3B |
| `mi50-mk` | AMD MI50 (32 GB) research notes, untested |

## Hardware

| | Instinct MI50 32 GB | Tesla P100 16 GB |
|---|---|---|
| GPU | Vega 20, `gfx906` | GP100, `sm_60` |
| Compute | 3840 SP, 60 CU | 3584 CUDA, 56 SM |
| Memory | 32 GB HBM2, 1024 GB/s | 16 GB HBM2, 732 GB/s |
| FP16 / FP32 | 26.5 / 13.3 TFLOPS | 18.7 / 9.3 TFLOPS |
| Board power | 300 W | 250 W |
| Host bus | PCIe 4.0 x16 | PCIe 3.0 x16 |
| Cooling | passive | passive |
| Display out | none (compute card) | none |
| Software | ROCm 5.7 last full support; Vulkan; no CUDA | CUDA 12.x, R580 until 2028 |

Host for the P100 numbers: FreeBSD 15.2, Linuxulator Rocky 9, CUDA 12.6.3,
driver 580.196.07, 8 CPU threads. The MI50 would run either natively on FreeBSD
with Vulkan or on a Linux host with ROCm.

## Measurements

`pp512` is prompt processing, `tg128` is token generation. Conditions differ;
this is not a controlled A/B.

| Card | Model | Quant | Backend | pp512 | tg128 | Source |
|---|---|---|---:|---:|---:|---|
| MI50 32 GB | Qwen3-30B-A3B | Q4_0, 16.18 GiB | ROCm 6.4.1, q8 KV, `-fa 1` | 1224.1 | 63.0 | eslowney |
| MI50 32 GB | Qwen3-30B-A3B | Q4_0, 16.18 GiB | ROCm 6.4.1, f16 KV, `-fa 1` | 1167.3 | 79.9 | eslowney |
| MI50 32 GB | Qwen3.6-35B-A3B | Q4_K_XL | ROCm, retune | 967.9 | 89.9 | sixvolts |
| MI50 32 GB | Gemma 4 31B | Q4_K_XL, dense | ROCm, retune | 220.3 | 27.9 | sixvolts |
| MI50 32 GB | Qwen3.8-27B | Q8_0, Q8 KV | ROCm 7.14, 64k ctx | - | 20.4 | Martin1701 |
| MI50 32 GB | Llama 2 7B | Q4_0 | Vulkan | 1127.4 | 117.9 | llama.cpp #10879 |
| MI50 32 GB | Llama 2 7B | Q4_0 | ROCm | 1040.6 | 87.4 | llama.cpp #15021 |
| P100 16 GB | Qwen3 8B | Q4_K_M | CUDA 12.8 | 683 | 38.4 | ComputingForGeeks |
| P100 16 GB | gpt-oss-20b | MXFP4 | CUDA 12.8 | 524 | 65.2 | ComputingForGeeks |
| P100 16 GB | Groot 19B-A3B | Q4_K_M, 262k | CUDA 12.6, graphs | - | 35-48 | `p100-groot` |
| P100 16 GB | Flint 40B-A2.5B | IQ3_XXS, 48k | CUDA 12.6, graphs | - | 37-39 | `p100-flint` |

The MI50 rows use different models and contexts. The comparable points:

- **8B dense:** P100 38.4 t/s, MI50 71-118 t/s (1.8-3.1x).
- **20-30B MoE:** P100 65.2 t/s on gpt-oss-20b; MI50 73-90 t/s on
  30-35B-A3B. Not the same model, but the MI50 is ahead.
- **Prefill:** P100 524-683 t/s; MI50 864-1224 t/s (1.3-2.3x).
- **Capacity:** MI50 fits 27B at Q8 with 114k context; the P100 does not fit
  that model at Q8 at all.

A 27B Q8 model on the MI50 decodes 22.8 t/s at 2k, 22.0 at 16k and 20.4 at
64k. With MTP it reaches 28.8 t/s at 64k; the maximum context is 114,688 with
`-ub 512`. That is the main argument for the card: 32 GB and 1 TB/s at a low
price, not raw dense throughput.

## What the gfx906 forks change

The upstream ROCm backend has no gfx906 tuning. The forks below add it. None of
this applies to the FreeBSD Vulkan build.

| # | Change | Origin | Effect | Switch |
|---|---|---|---|---|
| 1 | gfx906 HIP build | upstream | baseline | `-DGGML_HIP=ON -DAMDGPU_TARGETS=gfx906` |
| 2 | Kernel retune | sixvolts | +18% PP, +24% TG on dense 31B; +12% PP on 35B MoE | `gfx906-perf` branch |
| 3 | Prefill/fill tuning, DFlash2 | milpster | +37% PP16k, +16% at 120k fill, +43% TG with DFlash2 | `master`; 250k on 40 GB |
| 4 | Flash attention for D=128 | eslowney | 30B-A3B, 32k on one card; pp512 1224 | D=128 models only |
| 5 | GQA6 decode, MTP, repack | Martin1701 | 22.8 t/s at 2k, 20.4 at 64k, 114k context | Q8 KV, `-fa on` |
| 6 | Q8_0 weight repack | iacopPBK | part of 2, 3 and 5 | `GGML_CUDA_REPACK_Q8_0=1` |
| 7 | Packed-byte subtraction | upstream #29478 | +9-10% TG on the Q6_K lane | merged in the forks |
| 8 | Vulkan backend | upstream | FreeBSD only; 7B Q4 117.9 t/s on Linux | `-DGGML_VULKAN=ON` |
| 9 | 4-card enumeration fix | FreeBSD forum, Nov 2026 | all four MI50 get a RADV device | `drm_sysctl_freebsd.c` patch |
| 10 | Clocks | community | 1825 MHz core, 1125 MHz HBM, 300 W | `rocm-smi` |

The `milpster` fork reports 320.0 -> 439.6 t/s PP16384 and 241.1 -> 280.7 t/s
at 120k fill, with TG parity in the naked pair and +43% TG with DFlash2
speculative decoding. Its 250k context figure is on 40 GB, i.e. two cards, not
one.

The `sixvolts` numbers are on one MI50 32 GB at 1825 MHz core / 1125 MHz HBM /
300 W, `-fa 1`:

| Model | Stock pp/tg | Retune pp/tg |
|---|---:|---:|
| Gemma 4 31B dense, Q4_K_XL | 186.7 / 22.4 | 220.3 / 27.9 |
| Qwen3.6 35B-A3B MoE, Q4_K_XL | 864.4 / 89.9 | 967.9 / 89.9 |
| Qwen3.5 0.8B, Q4_K_XL | 4772 / 219.9 | 5324 / 220.3 |

## Build

Linux, upstream ROCm:

```sh
git clone https://github.com/ggml-org/llama.cpp
cmake -B build -DGGML_HIP=ON -DAMDGPU_TARGETS=gfx906 -DCMAKE_BUILD_TYPE=Release
cmake --build build -j"$(nproc)"
# -> build/bin/llama-server; ROCm 5.7 is the last full gfx906 release
```

Linux, gfx906 fork:

```sh
git clone https://github.com/milpster/gfx906-llama-cpp
cd gfx906-llama-cpp
cmake -B build -DGGML_HIP=ON -DAMDGPU_TARGETS=gfx906 -DCMAKE_BUILD_TYPE=Release
cmake --build build -j"$(nproc)"
# -> build/bin/llama-server with the gfx906 kernels
```

FreeBSD, Vulkan only:

```sh
pkg install drm-kmod gpu-firmware-kmod mesa-libs mesa-dri \
    vulkan-loader vulkan-tools cmake git
sysrc kld_list+=amdgpu
# reboot; the MI50 has no display out, keep the console on the BMC or iGPU
vulkaninfo --summary | grep -i mi50
# -> AMD Instinct MI60 / MI50 (RADV VEGA20)
git clone https://github.com/ggml-org/llama.cpp
cmake -B build -DGGML_VULKAN=ON -DCMAKE_BUILD_TYPE=Release
cmake --build build -j"$(sysctl -n hw.ncpu)"
# -> build/bin/llama-server; there is no ROCm on FreeBSD
```

On a four-card FreeBSD host with an ASPEED VGA adapter, `drm-kmod` can enumerate
only two of the four cards because the `hw.dri` sysctl list has a gap. A forum
user fixed it in `drivers/gpu/drm/drm_sysctl_freebsd.c` of
`graphics/drm-latest-kmod` (drm 6.12.85) by handling the gap; the change was not
merged upstream at the time of writing. Without it, only two MI50s appear in
`vulkaninfo` even though all four are visible in `pciconf`.

## Benchmark kit

`mi50/models.ini` holds the router presets; `scripts/bench-all.sh` runs the
`llama-bench` matrix and the context ladder. `bench/README.md` has the matrix
and commands; `results/README.md` is the results template.

```sh
export LLAMA_BENCH=/path/to/llama.cpp/build/bin/llama-bench
export LLAMA_SERVER=/path/to/llama.cpp/build/bin/llama-server
export MODELS_DIR=/models
./scripts/bench-all.sh
# -> results/2026-..-mi50/
```

## Configuration

| Setting | Default | Effect |
|---|---|---|
| `-ngl 99` | 0 | all layers on the GPU; 32 GB fits 27B at Q8 |
| `-fa on` | off | flash attention; required for long context on gfx906 |
| `-ctk q8_0 -ctv q8_0` | f16 | saves KV memory; on the 30B test TG dropped 79.9 -> 63.0 |
| `-ub 2048` | 512 | faster prefill up to about 66k; use `-ub 512` above 90k |
| `GGML_CUDA_NO_PEER_COPY=ON` | off | multi-card gfx906; peer copies crash the HIP runtime |
| `GGML_CUDA_REPACK_Q8_0=1` | off | weight repack; part of the fork gains |
| `GGML_CUDA_REPACK_Q5_1=1` | off | weight repack for Q5_1 |
| 1825 MHz core / 1125 MHz HBM | 1725 / 1000 | +clock; 300 W, needs airflow |
| ROCm 5.7 | - | last release with full gfx906 support |
| ROCm 6.x/7.x/10.x | - | gfx906 unsupported; community builds or Vulkan |

## FreeBSD

FreeBSD has **no ROCm**. The Q3 2026 status report puts it plainly: the
`amdkfd` driver compiles, links and loads, `/dev/kfd` exists, but
`rocr-runtime` is not finished and the toolchain is not usable. The only
compute path is Vulkan (or OpenGL), and llama.cpp's Vulkan backend is the only
native option.

What works, per forum reports:

- `amdgpu` from `drm-kmod` attaches to Vega 20; `RADV VEGA20` exposes the card.
- Two MI50s run llama.cpp Vulkan on FreeBSD 15; a four-card server needs the
  enumeration patch above.
- Vulkan reports `matrix cores: none` for gfx906. The MFMA units are not used by
  the Vulkan backend; the gfx906 HIP forks do not help here.

What does not:

- ROCm: absent. No `rocr-runtime`, no HIP, no `rocm-smi`.
- OpenCL: `clover` hangs the GPU (`amdgpu_job_timedout`); `rusticl` finds no
  device. Use Vulkan only.
- Unloading `amdgpu` after use panics on at least one MI50 system; do not unload
  it at runtime.
- No FreeBSD MI50 benchmark numbers were found. Expect Linux Vulkan-level
  results at best, and below the ROCm fork numbers.

## P100 comparison

The P100 is the smoother card on this host: CUDA 12.6, the `sm_60` CUDA-graphs
patch, a working router and 16 GB. The MI50 is the cheaper 32 GB card, but on
FreeBSD it is a separate Vulkan build with no ROCm and no matrix-core path.

| | MI50 32 GB | P100 16 GB |
|---|---|---|
| VRAM | 32 GB | 16 GB |
| Bandwidth | 1024 GB/s | 732 GB/s |
| Dense 8B decode | 71-118 t/s | 38.4 t/s |
| MoE 20-30B decode | 73-90 t/s | 65.2 t/s (gpt-oss-20b) |
| Prefill | 864-1224 t/s | 524-683 t/s |
| 27B Q8 at 64k | 20.4 t/s, fits | does not fit |
| Software on FreeBSD | Vulkan only | CUDA, patched |
| Software on Linux | ROCm 5.7/community, Vulkan | CUDA |
| Driver horizon | ROCm EOL; Mesa | R580 until 2028 |

The MI50 wins on capacity and bandwidth, and on Linux it wins on throughput
once a gfx906 fork is used. On FreeBSD it wins only on capacity; the CUDA P100
is faster per watt and far less work to operate.

For the P100 models: Groot 19B-A3B Q4 (11 GB) fits both cards. Flint is
the interesting case; see the next section. The MI50 would allow higher quants
and longer KV, but only through a second Vulkan server. It is not a drop-in
replacement for `p100_llama`.

## Flint

Flint is 39.8B total / 2.5B active, a MoE model. IQ3_XXS is 14.5 GB,
IQ2_XXS 11.9 GB. The 128k KV estimate of 1.8 GB comes from the P100 ladder at
`q8_0`; the IQ4/Q4/Q5 sizes are approximate.

| Flint configuration | P100 16 GB | MI50 32 GB |
|---|---|---|
| IQ3_XXS, 48k, `q4_0` KV | fits, 14.46 GB, 37.4 t/s | fits |
| IQ3_XXS, 128k | ~16.3 GB, does not fit | fits |
| IQ2_XXS, 128k, `q8_0` KV | fits, 13.73 GB, 41.2 t/s | fits |
| IQ4_XXS, 128k | ~22 GB, does not fit | fits |
| Q4_K_M, 128k | ~26 GB, does not fit | fits, tight |
| Q5_K_M, 128k | ~30 GB, does not fit | fits, very tight |

At 48k the P100 tops out at IQ3. At 128k the P100 is limited to IQ2 while the
MI50 fits IQ4 or Q4_K_M; that is the real difference for Flint, more than the
context length itself.

| | P100 16 GB | MI50 32 GB |
|---|---:|---:|
| Flint decode, current config | 37-41 t/s | no direct number |
| 30B-A3B MoE decode, ROCm | - | 73-90 t/s |
| 30B-A3B MoE decode, Vulkan | - | ~73 t/s |
| Flint prefill | 389 t/s | - |
| 35B-A3B prefill | - | 864-968 t/s |

There is no public Flint benchmark on the MI50. The 30B-A3B rows are proxies:
Flint has 2.5B active against 3B, so 60-90 t/s on ROCm and 50-75 t/s on Vulkan
is an estimate, not a measurement. At 128k depth there is no data; flash
attention and 1 TB/s help, but attention cost grows.

The MI50 wins on Flint capacity and on Linux ROCm throughput. The P100 wins on
software: CUDA 12.6, the `sm_60` CUDA-graphs patch, and a working Flint at
48k/IQ3 or 128k/IQ2. A FreeBSD MI50 has no ROCm and no graph-capture
equivalent; the ROCm fork numbers do not transfer. A V100 32 GB is the safer
CUDA route to IQ4 at 128k.

## R730

The MI50 fits a PowerEdge R730 only with Dell's GPU enablement kit. Dell
supports two 300 W full-length double-wide GPUs; one card goes in slot 4 on
Riser 2 (x16), two need the optional Riser 3 and slots 4 and 6. Both CPUs and
two 1100 W PSUs are required.

| Item | R730 | MI50 32 GB |
|---|---|---|
| PCIe | 3.0 x16 | 4.0 x16, trains at 3.0 |
| Length | full-length slots | 267 mm |
| Slots | 2x double-wide, 300 W | dual-slot |
| Power | GPU kit: 6-pin + 8-pin; 2x 1100 W | 300 W; 2x 8-pin or 1x 6-pin + 1x 8-pin |
| Cooling | GPU shroud, 30 C inlet max | passive |
| Dell support | Tesla/GRID/FirePro | not listed |

Some 32 GB listings show 2x 8-pin, others 1x 6-pin + 1x 8-pin; check the card.
The Dell GPU cable is 6-pin + 8-pin, so a 2x 8-pin card needs a second 8-pin
cable or an adapter.

The R730 fans may run at 100% with an uncertified card. The third-party PCIe
fan response can be disabled through iDRAC/racadm, but the server is a loud 2U
either way. Enable Above 4G decoding and PCIe atomics; AMD Instinct needs the
atomics. Dell does not list the MI50, so test with a return option.

## Status

- **Not tested on MI50 hardware.** No card was available for this branch. The
  benchmark kit in `bench/` and the router presets in `mi50/models.ini` are
  prepared but have not been run.
- **Flint on MI50:** no direct benchmark. The 60-90 t/s ROCm and 50-75 t/s
  Vulkan figures are proxies from 30B-A3B MoE; the capacity table uses the
  measured P100 KV sizes.
- **R730:** desk research. GPU enablement kit, optional Riser 3, 2x 1100 W PSUs
  and BIOS atomics were not tested here; the MI50 is not Dell-supported.
- Linux: ROCm 10 does not support gfx906; ROCm 5.7 is the last full release.
  The forks above are community work; numbers vary with clocks and cooling.
- FreeBSD: Vulkan works, ROCm does not. No MI50 benchmark was found.
- The 250k context result is on 40 GB (two cards), not one.
- Q8 KV costs decode speed on the 30B test: 79.9 -> 63.0 t/s.
- Multi-card gfx906 peer copies crash; `GGML_CUDA_NO_PEER_COPY=ON` is required.
- The four-card FreeBSD enumeration fix is a local patch, not upstream.

## Sources

- [p100-groot README](https://github.com/baud-9600/llamacpp-mk/blob/p100-groot/README.md) and [p100-flint README](https://github.com/baud-9600/llamacpp-mk/blob/p100-flint/README.md)
- [Dell R730 GPU installation guidelines](https://www.dell.com/support/manuals/en-us/poweredge-r730/r730_ompublication/gpu-card-installation-guidelines)
- [Dell R730 GPU enablement kit notes](https://maxdoubin.com/blog/dell-r730-gpu-enablement-kit)
- [TechPowerUp: Radeon Instinct MI50](https://www.techpowerup.com/gpu-specs/radeon-instinct-mi50.c3335)
- [R730 third-party PCIe fan workaround](https://seanthegeek.net/posts/how-to-stop-all-fans-from-running-at-100-when-a-third-patry-gpu-is-installed-in-a-dell-13th-generation-poweredge-server/)
- [FreeBSD ROCm status, Q3 2026](https://www.freebsd.org/status/report-2026-07-2026-09/rocm/)
- [FreeBSD forum: MI50, Vulkan and OpenCL](https://forums.freebsd.org/threads/opencl-crashes-the-gpu-amd-mi50.102074/)
- [FreeBSD forum: four MI50s and Vulkan enumeration](https://forums.freebsd.org/threads/vulkan-driver-only-loaded-on-some-gpus.101265/)
- [llama.cpp discussion #17288: MI50 on FreeBSD](https://github.com/ggml-org/llama.cpp/discussions/17288)
- [llama.cpp discussion #10879: Vulkan performance](https://github.com/ggml-org/llama.cpp/discussions/10879)
- [llama.cpp discussion #15021: ROCm performance](https://github.com/ggml-org/llama.cpp/discussions/15021)
- [milpster/gfx906-llama-cpp](https://github.com/milpster/gfx906-llama-cpp)
- [sixvolts/llamacpp-gfx906-furnace](https://github.com/sixvolts/llamacpp-gfx906-furnace)
- [eslowney/llama.cpp-gfx906](https://github.com/eslowney/llama.cpp-gfx906)
- [Martin1701/MI50-llama.cpp](https://github.com/Martin1701/MI50-llama.cpp)
- [iacopPBK/llama.cpp-gfx906](https://github.com/iacopPBK/llama.cpp-gfx906)
- [ComputingForGeeks: used datacenter GPUs for local AI](https://computingforgeeks.com/best-used-datacenter-gpu-local-ai/)
- [llamaperf: MI50 32 GB](https://llamaperf.com/gpu/amd-mi50-32gb)
- [ROCm system requirements](https://rocm.docs.amd.com/projects/install-on-linux/en/docs-6.3.3/reference/system-requirements.html)
- [ServerDeals: MI50 prices](https://serverdeals.at/en/model/amd-instinct-mi50)

## License

MIT, same as `llamacpp-mk`. Upstream llama.cpp and the cited forks are MIT;
the gfx906 patches and benchmarks carry the authorship of their respective
projects.
