# NVIDIA Tesla P100 (GP100, sm_60) inference on FreeBSD: llama.cpp and Strata

Pascal-specific build notes, patches and a working server setup for
llama.cpp and Strata on a Tesla P100-PCIE-16GB.

This branch, `p100-mk`, consolidates the former per-model `p100-*` branches
into one server tree. The engine is upstream llama.cpp at `7a4bee9` with the
sm_60 CUDA-graphs change, the Qwen4 tokenizer pre-type patch and full CUDA
FlashAttention for `q4_0`, `q8_0` and `f16` KV (`llama.cpp/scripts/build-qwen4.sh`),
built with `-DGGML_OPENMP=OFF`. It serves Groot, Inkling 2 Mini, Flint,
Qwen4, Bienenelfe Mini, Mistral 5 Nano (NemoChonk) and Metis Hybrid 27B from
one router on port 9931.

Bienenelfe 1.1 needs the sparse-attention work from llama.cpp PR
[#32891](https://github.com/ggml-org/llama.cpp/pull/32891) and does not load
on upstream `7a4bee9`; it is not part of the consolidated router.

The earlier prototux `c74c71a6` tree plus 9 Inkling patches remains on the
old `p100-*` branches for history. The sbendhiba v1.0.0 + 79 Pascal patches
stack is not part of this repo.

## Repository layout

| Path | Contents |
|---|---|
| `llama.cpp/patches/` | llama.cpp `sm_60` and Inkling 2 patches, plus the Qwen4 patch series |
| `llama.cpp/scripts/` | llama.cpp build and helper scripts |
| `strata/` | Strata P100 build script and Qwen4 server configs |
| `jail/p100/` | FreeBSD jail rc.d units (`p100_llama`, `strata`, fan control), model presets and GPU exporter |

## Measured on the P100

`llama-bench -p 512 -n 32 -r 1`, FreeBSD 15.2 jail with the Linuxulator
(Rocky 9 userland, CUDA 12.6.3, P100-PCIE-16GB). Router load VRAM is from
`nvidia-smi`.

| model | quant | size | context (max verified) | decode | prefill | VRAM |
|---|---|---:|---:|---:|---:|---:|
| Groot-19B-A3B | Q4_K_M | 10.85 GiB | 262144, q8_0 KV | 40.6 t/s | 587 t/s | 14,407 MiB |
| Inkling 2 Mini | Q4_0 | 13.89 GiB | 180224, q4_0 KV | 21.8 t/s | 147 t/s | 16,080 MiB |
| Inkling 2 Mini | IQ4_NL | 17.6 GiB | 8192, 4 CPU MoE | 3-4 t/s | - | - |
| Flint 39.8B | IQ3_XXS | 13.58 GiB | 49152, q4_0 KV | 42.9 t/s | 384 t/s | - |
| Flint 39.8B | IQ2_XXS | 11.08 GiB | 131072, q8_0 KV | 40.8 t/s | 456 t/s | - |
| Qwen4-35B-A3B | IQ4_XS, PLE Q2_0 | 24.46 GiB | 16384, 12 CPU MoE | 8.4-8.9 t/s (host) / 0.44 (jail cpuset) | 253-450 t/s | - |
| Bienenelfe Mini | Q4_K_M | 7.45 GiB | 262144, q8_0 KV | 70.2 t/s | 1135 t/s | 9,868 MiB |
| Bienenelfe Mini | Q6_K | 10.02 GiB | 262144, q8_0 KV | 71.5 t/s | 1025 t/s | - |
| Metis Hybrid 27B | UD-Q2_K_XL + LoRA | 9.3 GiB | 262144, q4_0 KV | 9.6 t/s | 9-14 t/s | 14,652 MiB |
| Mistral 5 Nano | UD-IQ2_XXS | 24.9 GiB | 4096, 22 CPU MoE | 1.23 t/s | 1.48 t/s | - |
| Bienenelfe 1.1 | IQ2_XS | 19.9 GiB | not in 7a4bee9 router | 5.5-6.2 t/s (PR tree) | 17.8 t/s | - |

Thread count matters: 4 threads is faster for the small and medium MoE models
on the 8-logical-CPU jail cpuset; Inkling and Metis prefer 8. The previous
FA-off numbers were: Bienenelfe Mini 100.2/66.6 t/s (Q4_K_M) and 88.3/64.4
(Q6_K); Inkling 32k/32 t/s; Flint IQ3 389/37-39 t/s; Groot 615/35-48 t/s.

## Groot-19B-A3B

`Groot-19B-A3B` (`qwen35moe`, 41 blocks, hybrid recurrent/full attention) fits
in VRAM at the full 262144 context with q8_0 KV:

```sh
llama-bench -m /catalogue/Groot-19B-A3B-261023-Q4_K_M.gguf -ngl 99 -t 4 \
    -fa on -ctk q8_0 -ctv q8_0 -b 2048 -ub 1024 -lm none -lzm off \
    -p 512 -n 32 -r 1
# -> pp512 586.96 t/s, tg32 40.64 t/s
```

Long context: needle test passed at 10k, 25k, 30k and 100k tokens with
`-c 262144`; router load used 14,407 MiB VRAM.

## Inkling 2 Mini

The Q4_0 requant (13.89 GiB) is the working preset. With full CUDA
FlashAttention and q4_0 KV:

```sh
llama-bench -m /models/Inkling-2-Mini-Q4_0.gguf -ngl 99 -t 8 \
    -fa on -ctk q4_0 -ctv q4_0 -b 256 -ub 128 -lm none -lzm off \
    -p 512 -n 32 -r 1
# -> pp512 147.19 t/s, tg32 22.06 t/s
```

Max context fitting the 16 GB card with full GPU offload and q4_0 KV is
180224 tokens (16,080 MiB at load; 196608 leaves too little headroom and
327680 requests a 2880 MiB KV cache and fails `cudaMalloc`). Batch 1024 /
ubatch 512 raised prefill to 301.63 t/s but did not fit at 163840 context;
the 180224 preset keeps batch 256 / ubatch 128. The old `kv-offload = off`
kept KV on the CPU and was removed. IQ4_NL (17.6 GiB) needs 4 CPU expert
blocks (`n-cpu-moe 4`) and stays at 8k context.

The prototux patch stack added CUDA FlashAttention with Inkling's indexed
relative-position bias, DSpark speculative decoding, fused glue kernels
(realugbun), position bias in prefill, maskless q4 KV decode and thinking-off
answers. DSpark is not enabled in the presets; MTP/speculative decoding is not
worth it on the P100 after CUDA graphs (Groot acceptance 0.66, 0.48 at n=4).

## Flint 39.8B

Flint (39.8 B total, 2.5 B active) is served in three presets: `IQ3_XXS` at
48k with q4_0 KV, `IQ2_XXS` at 128k with q8_0 KV, and `IQ2_XXS-48k` as the
controlled pair. Re-measured on 2026-12-23 with full CUDA FlashAttention and
4 threads, batch 512 / ubatch 256:

```sh
llama-bench -m /catalogue/flint-UD-IQ3_XXS.gguf -ngl 99 -t 4 -fa on \
    -ctk q4_0 -ctv q4_0 -b 512 -ub 256 -p 512 -n 32 -r 1
# -> pp512 384.43 t/s, tg32 42.94 t/s
llama-bench -m /catalogue/flint-UD-IQ2_XXS.gguf -ngl 99 -t 4 -fa on \
    -ctk q8_0 -ctv q8_0 -b 512 -ub 256 -p 512 -n 32 -r 1
# -> pp512 456.33 t/s, tg32 40.80 t/s
```

Context ladder with the 16 GB card: IQ3_XXS + `q4_0` KV reaches 24k/32k/48k at
14.22/14.30/14.46 GB and 38.8/37.8/37.4 t/s decode; IQ2_XXS + `q8_0` KV reaches
64k/128k at 12.64/13.73 GB and 31.0/41.2 t/s. Decode is launch-bound: 10.5 t/s
without CUDA graphs, 41 t/s with them.

## Qwen4-35B-A3B

`Qwen4-35B-A3B` (`qwen4exp`, 56.38 B total, 3 B active, 40 blocks, 256 experts,
8 used) uses the 26.3 GB `qwen4-35b-a3b-ple-q2_0.gguf` quant. The 5.5 GB
`per_layer_token_embd` table and 12 of 40 expert blocks stay on the CPU; the
remaining weights use about 14.2 GiB VRAM at 16k context:

```sh
GGML_CUDA_GRAPH_CHUNK_SIZE=0 llama-server \
    -m /models/qwen4-35b-a3b-ple-q2_0.gguf \
    -ngl 99 --n-cpu-moe 12 -ot per_layer_token_embd=CPU \
    -lm none -lzm off -fa off -b 1024 -ub 512 -c 16384 -np 1 -t 8 \
    --host 0.0.0.0 --port 9931
```

Measured 2026-12-22 on srv01 as a host process (8 threads, 48 logical CPUs):
decode 8.4-8.9 t/s, prompt eval 340-450 t/s, VRAM 15,063 MiB at load and
16,006 MiB flat after ten prompts up to 12k tokens. Inside the 8-logical-CPU
jail cpuset the same config measured 0.44 t/s decode and 253 t/s prefill on
2026-12-23; the model is CPU-MoE-bound. The `ub 512` and
`GGML_CUDA_GRAPH_CHUNK_SIZE=0` flags keep the CUDA graph cache flat.

## Bienenelfe Mini and Bienenelfe 1.1

The Mini models (`bienenelfe1`, 11.92 B parameters, 3.5 B active) fit wholly
in the P100 at the full 262144 context with q8_0 KV:

```sh
llama-bench -m /catalogue/Bienenelfe-Mini-Q4_K_M.gguf -ngl 99 \
    -lm none -lzm off -fa on -ctk q8_0 -ctv q8_0 -t 4 -b 2048 -ub 1024 \
    -p 512 -n 32 -r 1
# -> pp512 1135.49 t/s, tg32 70.15 t/s
llama-bench -m /catalogue/Bienenelfe-Mini-Q6_K.gguf -ngl 99 \
    -lm none -lzm off -fa on -ctk q8_0 -ctv q8_0 -t 4 -b 2048 -ub 1024 \
    -p 512 -n 32 -r 1
# -> pp512 1025.25 t/s, tg32 71.50 t/s
```

Router load of Q4_K_M at 262144 context used 9,868 MiB VRAM. On the older
FA-off build the numbers were 100.2/66.6 t/s and 88.3/64.4 t/s. The preset
path bug pointing Q4_K_M at the Inkling file was fixed to
`/models/Bienenelfe-Mini-Q4_K_M.gguf`.

Bienenelfe 1.1 (`kolibri1`, 78 B total, 3.5 B active) uses sparse attention
and a dense prefix from llama.cpp PR
[#32891](https://github.com/ggml-org/llama.cpp/pull/32891) at `d7461c9`; that
tree is not merged into `7a4bee9`, so the 19.9 GiB IQ2_XS file does not load in
the consolidated router. Earlier measurements on the PR tree with 18-20 CPU
expert blocks were 5.5-6.2 t/s decode and 17.8 t/s prefill at 4k context.

## Mistral 5 Nano (NemoChonk)

The 95.2 B A7B `NemoChonk-Nano-95B-A7B-Preview-UD-IQ2_XXS.gguf` (24.9 GiB,
40 layers, 512 experts, 10 used, shared expert) needs expert offload on 16 GB.
The preset uses 22 of 40 expert blocks on the CPU, batch 2048 / ubatch 1024,
4 threads, flash attention off and 4096 context. Measured on the `7a4bee9`
build: `pp16 1.48 t/s`, `tg16 1.23 t/s`. It is much slower than Qwen4 because
the active expert set is larger.

## Metis Hybrid 27B

Metis Hybrid 27B (GreenPT) is a rank-16 PEFT LoRA adapter on
`Qwen/Qwen3.8-27B` (arch `qwen35`, 65 blocks, 262k context). The adapter was
converted to a 159 MB GGUF LoRA with `convert_lora_to_gguf.py` at `7a4bee9`
after skipping the three trained token-adapter rows (only needed for the
separate pointer decision head; they do not affect chat). The base is
`/catalogue/Qwen3.8-27B-UD-Q2_K_XL.gguf` (9.95 GB) and the adapter is
`/catalogue/metis-hybrid-27b-lora.gguf`. The model name canonicalises to
`Metis-Hybrid-27B:Q2_K_XL` in the router.

```sh
llama-server -m /catalogue/Qwen3.8-27B-UD-Q2_K_XL.gguf \
    --lora /catalogue/metis-hybrid-27b-lora.gguf \
    -ngl 99 -c 262144 -ctk q4_0 -ctv q4_0 -fa on \
    -b 2048 -ub 512 -t 8 -np 1 -lm none -lzm off \
    --host 0.0.0.0 --port 9931
```

Measured on 2026-12-23 on srv01 (8 threads, 262k context, 14.7-15.8 GiB
VRAM): decode 9.57 t/s (35-token answer), prompt eval 8.7 t/s (39-token
prompt) and 14.2 t/s (57-token prompt). `-fa on` is required for quantized V
cache; the scheduler reports `Flash Attention over K/V rows is not supported,
set to disabled` for this hybrid model and falls back to plain attention. The
router preset uses `lora = /catalogue/metis-hybrid-27b-lora.gguf` and answers
basic math (`17*23` -> `391`).

## Why this is fast on Pascal

Decode on a P100 is not bandwidth-bound but launch-bound: the GPU sits at
35-45 W of 250 W. Two things matter:

- **CUDA graphs.** Upstream disables them for compute capability below 7.5.
  The one-line change in `llama.cpp/patches/0010-cuda-graphs-sm60.patch` removes that
  gate (idea: upstream PR #27721, which only enables sm_61). With the gate
  removed, Inkling went from 9.2 to 32 t/s and Flint from 10.9 to 41 t/s on
  the prototux tree.
- **Full CUDA FlashAttention and thread count.** Compiling the q4_0/q8_0/f16
  FA instances on 7a4bee9 raised Bienenelfe Mini prefill from 100 to 1135 t/s
  and Inkling prefill from 126 to 147-302 t/s. 4 threads beat 8 for the
  smaller MoE models on the 8-logical-CPU jail cpuset.

MTP is not worth it on the P100 after CUDA graphs: the draft head costs more
than it saves (acceptance 0.66 for Groot, 0.48 at n=4).

## Strata P100 experiment (2026-12-24)

Strata is usable on the P100 through Linuxulator and keeps the consolidated
llama.cpp router as the default. The P100 snapshot under
`/usr/local/share/strata/engine/qwen4` was built with
`-DCMAKE_CUDA_ARCHITECTURES=60 -DSTRATA_EXPERIMENTAL_SM60=ON
-DSTRATA_GEOMETRY=q4_lite` (build script `strata/build-qwen4-sm60.sh`; binary
installed as `/usr/local/bin/strata`, `strata 0.1.73`) and served by the
bundled FreeBSD Python `server.py` with `backend: cuda`,
`LD_PRELOAD=/root/dummy-uvm.so` and DFlash2 (`--spec 8 --draft-conf 0.45`).
Qwen4 ran at `--max-context 262144 --kv int8 --kv-resident 20480 --ple-io
ram --vram-reserve-mib 448` with 15.8 GiB VRAM and about 16 GiB experts in
RAM. Server configs live in `/usr/local/etc/strata/qwen4-q4.json` and
`qwen4-q4kxl.json`, model packs under `/catalogue/qwen4-strata/`, and the
`strata` rc.d unit starts the server on port 8081 (stop `p100_llama` first;
only one engine can hold the P100).

Measured 2026-12-24 on srv01 (same 8-logical-CPU jail cpuset):

| Model / pack | Prompt | Decode | Notes |
| --- | --- | --- | --- |
| Existing Qwen4 pack + engram IQ4_NL | 44 tokens, 300 generated | 52.5 t/s steady (27.3 t/s first request) | 167/245 drafts accepted |
| Existing Qwen4 pack + engram IQ4_NL | 952 tokens, 200 generated | 351.4 t/s prefill, 41.3 t/s decode | 136/203 drafts accepted |
| Existing Qwen4 pack + engram IQ4_NL | 12803 tokens, 20 generated | 1048.6 t/s prefill, 28.8 t/s decode | recovered `COBALT-ORCHID-7319` at 12.8k |
| UD-Q4_K_XL pack + engram IQ4_NL | 952 tokens, 200 generated | 535.4 t/s prefill, 21.7 t/s decode | 5849 VRAM experts vs 7322 |

The llama.cpp Qwen4 preset was capped at 16384 context and about 8.4-8.9 t/s
decode. Strata reaches 262144 context and 2.4-6x decode, but stays below the
upstream P100 report of 108-130 t/s decode / 1000+ t/s prefill: that machine
has 14 cores / 28 threads, while this jail has 8 logical CPUs and
`RLIMIT_MEMLOCK=0` so the 10.7 GiB PLE table cannot be pinned. The larger
UD-Q4_K_XL experts leave fewer slots in VRAM (5849 vs 7322), shifting work to
the CPU and halving decode speed. DFlash2 acceptance was 64-68%.

Strata has no FreeBSD package or port: the P100 engine is a CUDA 12.6 Linux
binary built under Linuxulator and depends on `strata`-specific patched
sources and model packs. The Inkling 2 Mini `strata-inkling` target was built
from the same snapshot on 2026-12-26 and tested against
`/models/Inkling-2-Mini-Q4_0.gguf` with `/usr/local/etc/strata/inkling2.json`
(32K context, fp8 KV, 2573/3072 experts in VRAM): a short chat request replied
`P100-STRATA-OK` at 22.0 t/s decode / 32.5 t/s prompt. Maya was not run; it
requires compute capability 7.0+ and calls Pascal experimental. The
consolidated jail router stays on llama.cpp.

## Quick start (FreeBSD jail)

The host is FreeBSD 15.2; the P100 is attached to the host driver, the jail
runs a Rocky 9 userland through the Linuxulator.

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
git clone https://github.com/baud-9600/llama-strata-mk
cd llama-strata-mk
git checkout p100-mk
./llama.cpp/scripts/build-qwen4.sh  # 7a4bee9 + sm_60 graphs + full CUDA FA
# -> llama.cpp-qwen4/build/bin/llama-server
```

The repo holds only the patches, build scripts and jail units: no llama.cpp
source tree. `llama.cpp/scripts/build-qwen4.sh` fetches `7a4bee9` and applies
`llama.cpp/patches/qwen4/`. CUDA 12.x is required: CUDA 13.0 removed offline compilation
for compute capabilities below 7.5, and driver branch 580 is the last that
supports Pascal (LTS through 2028). The Linux CUDA userland needs the
`dummy-uvm.so` shim (UVM does not exist in the FreeBSD driver); `LD_PRELOAD`
it for every run.

## Server setup

The llama.cpp binaries are installed as `/usr/local/bin/llama-server` and
`/usr/local/bin/llama-bench`, with the shared libraries under
`/usr/local/lib/llama.cpp/`. `jail/p100/models.ini` (installed as
`/usr/local/etc/p100-llama/models.ini`) holds all presets and flags. The
router loads one model at a time (`--models-max 1`) and unloads the previous one on switch:

```sh
GGML_CUDA_GRAPH_CHUNK_SIZE=0 llama-server --models-preset /usr/local/etc/p100-llama/models.ini \
    --models-max 1 --jinja --no-webui --host 0.0.0.0 --port 9931
```

`jail/p100/p100_llama` is the rc.d unit and `jail/p100/nvidia_gpu_exporter`
exposes the GPU metrics on port 9835. The jail uses the adapted Dell R730 fan controller
and dashboard from
[baud-9600/Dell-r730-GPU-Temp](https://github.com/baud-9600/Dell-r730-GPU-Temp)
with local IPMI (`/dev/ipmi0`, no iDRAC network), a 20-50 % chassis duty
curve, SQLite history and a Flask dashboard on port 8090. `jail/p100/fanctl.sh`
remains the earlier lightweight night-aware controller (night idle 10 %, 25 %
under GPU load, max 50 % when warm).

## Patches

| patch | content |
|---|---|
| `0010-cuda-graphs-sm60.patch` | enable CUDA graphs below Volta (this repo) |
| `0011-qwen4-tokenizer-pre-type.patch` | map the Qwen4 tokenizer pre-type to Qwen 3.5 with `ignore_merges` (this repo) |
| `llama.cpp/patches/qwen4/0001-cuda-graphs-sm60.patch` | enable sm_60 CUDA graphs on the 7a4bee9 tree |
| 0001 prototux | CUDA flash attention with Inkling's indexed relative-position bias |
| 0002, 0006 | DSpark speculative decoding for Inkling |
| 0003 | fused Inkling glue kernels (realugbun) |
| 0004 | position bias in prefill, q8_0 KV read in place |
| 0005 | loop-KV sharing (off by default) |
| 0007 | maskless attention, q4 KV, GQA decode |
| 0008 | multi-stream decode inside the CUDA graph |
| 0009 | thinking-off answer path |

## What did not work

- **MTP/speculative decoding** on Groot/Qwen4: draft head overhead exceeds the
  saved decode steps on the P100.
- **FA stub / FA off**: Bienenelfe Mini prefill was 100 t/s instead of 1135.
- **FA-off q4_0 KV at 180k Inkling context**: 16080 MiB at ub 128; ub 512
  fails `graph_reserve` compute buffer allocation at 163840.
- **Qwen4 in the 8-CPU jail cpuset**: 0.44-0.6 t/s instead of 8.4-8.9 t/s when
  the host process can use 48 logical CPUs.
- **Bienenelfe 1.1 on upstream 7a4bee9**: fails loading
  `blk.0.ffn_gate_inp.weight`; needs the PR #32891 tree.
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
authors as listed in `llama.cpp/patches/README.md`.
