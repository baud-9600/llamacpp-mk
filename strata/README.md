# Strata on the Tesla P100

Strata runs on the P100 through the Linuxulator. The jail install uses:

| Path | Contents |
|---|---|
| `/usr/local/bin/strata` | `strata 0.1.73`, CUDA 12.6 `sm_60` binary (`q4_lite`) |
| `/usr/local/lib/strata/` | `libstdc++.so.6` for the binary |
| `/usr/local/share/strata/engine/qwen4/` | Qwen4 engine source snapshot and Python server |
| `/usr/local/etc/strata/` | `qwen4-q4.json`, `qwen4-q4kxl.json` |
| `/catalogue/qwen4-strata/` | model packs, trunk/engram GGUF files and DFlash2 pack |
| `/var/log/strata/` | server log |
| `/usr/local/etc/rc.d/strata` | rc.d unit (`strata_enable`, `strata_config`, `strata_port`) |

Build the binary with `strata/build-qwen4-sm60.sh` (source defaults to
`/usr/local/share/strata/engine/qwen4`), then install it as
`/usr/local/bin/strata`.

The `strata` rc.d unit serves `/usr/local/etc/strata/qwen4-q4.json` on port
8081 by default. Stop `p100_llama` first: both engines need the P100. Select
the other presets with `strata_config="/usr/local/etc/strata/qwen4-q4kxl.json"`
in `/etc/rc.conf`.

Measured results and caveats are in the top-level `README.md`.

## Inkling 2 Mini

The `strata-inkling` binary from the same engine snapshot runs Inkling 2 Mini
GGUF directly (`strata 0.1.73` layout, built with `strata/build-inkling-sm60.sh`
and installed as `/usr/local/bin/strata-inkling`). The jail config serves the
existing `/models/Inkling-2-Mini-Q4_0.gguf` at 32768 context with fp8 KV:

```sh
/usr/local/etc/rc.d/p100_llama stop
env strata_enable=YES \
    strata_config=/usr/local/etc/strata/inkling2.json \
    /usr/local/etc/rc.d/strata start
```

The serve tokenizer is exported from the GGUF once:

```sh
/usr/local/bin/strata-inkling --export-tokenizer \
    /models/Inkling-2-Mini-Q4_0.gguf /usr/local/etc/strata/tokenizer-inkling2-raw
PYTHONPATH=/usr/local/share/strata/engine/qwen4/terminal \
    /usr/local/bin/python3.12 -c 'from tools import inkling_tokenizer; \
inkling_tokenizer.convert_files(
    "/usr/local/etc/strata/tokenizer-inkling2-raw/tokenizer.hf.json",
    "/usr/local/etc/strata/tokenizer-inkling2-raw/chat_template.jinja",
    "/usr/local/etc/strata/tokenizer-inkling2")'
```

Measured 2026-12-26 in the 8-CPU jail: 2573 of 3072 experts in VRAM, 499 on
the host, 32K context; short reply 22.0 t/s decode, 32.5 t/s prompt, and a
short chat request returned `P100-STRATA-OK`. The smaller GSQ-RCO IQ3_S model
fits all experts in VRAM and is the faster option from the upstream report.
