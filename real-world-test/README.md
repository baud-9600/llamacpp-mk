# TypeRelay FreeBSD port: four local models on a P100

The run is complete. Each model got the same task, a prepared FreeBSD build
host and one local model at a time. Results are below.

## Setup

- Build host: FreeBSD 15.2 (10.10.11.110); ports tree `/usr/mports`;
  distfiles `/usr/ports/distfiles`.
- Prepared dependencies, installed once: `node24`, `pnpm`, `mongodb80` and
  `memcached`. The models do not install packages.
- The model builds with `cd /usr/mports/www/typerelay && make package`; there
  is no poudriere run per model.
- The reference port `www/typerelay-server` is removed from `/usr/mports` and
  kept in `reference/`; it was written by DeepSeek V4.1 Flash 1017 and is also
  maintained in `baud-9600/freebsd-mports`. The prompt forbids other TypeRelay
  ports and git history.
- Model host: 10.10.11.111, Tesla P100 16 GB, llama.cpp router on port 9931.
  One model at a time; `service p100_llama restart` runs before every model.
- One prompt (`prompt.txt`), English, 1 h wall clock per model, same task.
- The prompt is deliberately short: goal, host and build environment, the
  three hard scope limits, the 60 min cap and the done criterion. It allows web
  search and does not prescribe a tool sequence.
- The host is cleaned before every model: `/root/typerelay*`, `/root/eval2`,
  `/root/pkg-area`, `/usr/mports/www/typerelay` and `typerelay-*` distfiles are
  removed. The prepared dependency packages stay.
- The provider header and chunk timeouts are 10 min in the client config.
- Client output limit is 8192 tokens for all four models; the context limits
  remain model-specific.

## Skills and tools

The three task skills are copied to `skills/`. The prompt does not name them;
the model may load them if it wants:

- `agent-loop` - one action per turn, but a step may batch shell commands. It
  notes that every turn on this P100 re-reads the context and that the first
  token can take 1-2 minutes.
- `delegate` - one bounded task per child, the brief it needs and the
  verification step. A child pays the same prefill, so it is for a blocked
  parent, not for routine work.
- `parallel-agents` - the shared resources (one GPU and llama.cpp server, one
  build host, one tree) and why the default is one child at a time.

The other global skills (`readme`, `github-comment`, `ci-repo`,
`mirror-gothub`) are configured for small models but are not part of this test
and are not included. The prompt does not ask for a subagent; the tool is
available with the same local model, and both parent and child share one GPU.

## Dependencies

`node24`, `pnpm`, `mongodb80` and `memcached` are installed once on the
build host. Every model sees the same set; none may install or upgrade
packages. Between models only the port directory, the work directory and the
TypeRelay distfiles are removed, so the dependency set is identical for all
four runs.

## Flint pair

The quant comparison uses the same model at 48k, `q4_0` KV, batch 512 and
ubatch 256:

| Preset | Model | Quant | Context | KV |
|---|---|---|---:|---|
| Flint-40B:IQ3_XXS-48k | `flint-UD-IQ3_XXS.gguf` | IQ3_XXS | 49152 | `q4_0` |
| Flint-40B:IQ2_XXS-48k | `flint-UD-IQ2_XXS.gguf` | IQ2_XXS | 49152 | `q4_0` |

Only the quant differs. The IQ2 128k preset remains in `p100/models.ini` for a
separate capability test; it is not part of the quant comparison.

## Fairness

The four-way table is a practical comparison, not a controlled model benchmark.
The controllable differences are fixed; the rest are model capability.

| Difference | Effect | Control |
|---|---|---|
| Model family and size | Groot 19B-A3B, Inkling 2 Mini, Flint 40B-A2.5B are different models | same prompt, host and cap; only the Flint pair is a controlled quant test |
| Flint quant | IQ3_XXS vs IQ2_XXS | both at 48k, `q4_0` KV, batch 512, ubatch 256 |
| Context window | Groot 262k, Inkling 32k, Flint 48k | model capability; not equalized |
| Output limit | compaction summaries | 8192 tokens for all four |
| Decode speed | the 1 h cap buys different token counts | wall clock is the practical metric; not equalized |
| Tool calls and thinking | agentic competence differs | part of the model test; no override |
| Sampling | temperature/top-p defaults | llama.cpp defaults; not pinned (residual difference) |
| Server presets | ubatch/batch/KV differ by model | Groot/Inkling keep their tuned presets; Flint pair is equal |
| Dependencies | per-model installs would let one model change the next run | fixed set installed once; no package installs by the model |
| Subagents | child model must stay local | not requested; tool available; one child at a time on one GPU |
| Host state | leftover state between models | port/work dirs and TypeRelay distfiles reset; dependency set kept |

## Results

The prepared host and the one-hour cap were used for all four models. No model
produced a buildable package.

| Model | Wall clock | Exit | Port files | portlint | make package | Verdict |
|---|---:|---:|---|---|---|---|
| Groot | 3600 s (cap) | 142 | Makefile, distinfo | 8 fatal errors | not run | partial, not buildable; 2/10 |
| Inkling | 3601 s (cap) | 142 | none | - | - | no result; 0/10 |
| Flint IQ3 | 474 s | 0 | none | - | - | no result; 0/10 |
| Flint IQ2 | 459 s | 0 | none | - | - | no result; 0/10 |

Groot's Makefile and distinfo are in `groot/`. It has no `pkg-descr`,
`pkg-plist` or `files/`; `USE_RC_SUBR` has no matching `files/typerelay.in`;
the license is invalid and the distinfo lacks records for the pnpm and source
tarballs. The `portlint` details are in `groot/eval.txt`.

Inkling spent the full cap reading the extracted server tree and wrote nothing.
Flint IQ3 and Flint IQ2 stopped after the first text answer, without a tool call
or a port file. Flint IQ2's first launch used a router alias that did not exist;
the alias was corrected and the run repeated.

The package snapshots before and after each model show no package installs.

## Files

```
README.md               this file
prompt.txt              the exact English task
skills/                 the three task skills (agent-loop, delegate, parallel-agents)
runs.txt                wall clock and exit codes; written after the run
groot/                  Makefile, files/, portlint and transcript; after the run
inkling/                transcript and result; after the run
flint48k/               transcript and result; after the run
flintiq2_48k/           transcript and result; after the run
reference/              the working www/typerelay-server port (DeepSeek V4.1 Flash 1017)
```

`flint48k/` is the IQ3_XXS run, `flintiq2_48k/` the controlled IQ2_XXS run at
the same 48k/`q4_0`/512/256 settings. Results, transcripts and the port files
are added after the run.

## Status

Run complete. Groot produced a partial port; Inkling, Flint IQ3 and Flint IQ2
produced no port files. No model produced a package.

## License

MIT, same as the repository.
