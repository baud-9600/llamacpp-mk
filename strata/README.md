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
