---
name: Parallel agents without collisions
description: Use before starting more than one agent, or when agents share a GPU, a repository, a build host or a cache; partitions the work and runs one child at a time on a single local model.
---

# Parallel agents without collisions

Two agents are parallel only when they share nothing. A single local model
server shares the GPU, so generation is serial even when the work is not.

## Shared resources

| Resource | What breaks with two owners |
|---|---|
| One GPU / llama.cpp server | Two children split decode speed and can evict the parent's context. |
| One working tree | `git index.lock`; `git add -A` sweeps the other's files. |
| One poudriere host | Two bulk runs fight over the jail, package repo and `.building`. |
| One distfiles cache | Two downloads of the same file; partial tarballs. |
| One signing key or device | Two installs racing; the wrong build is tested. |

## Partitioning

- One agent per repository or host. Never two agents in the same checkout.
- Different repositories with separate hosts may run in parallel; the GPU
  still serves one generation at a time.
- On this setup the poudriere host has one build owner. Other agents may read
  reference ports and logs, never write or build.
- Shared servers and accounts are read-only for everyone but their owner.

## What to tell each agent

- The exact directory or host it owns; everything else is out of bounds.
- Whether it may build, install or only read.
- That it must stage explicit paths, never `git add -A`.
- To report "build passed, device not checked" instead of claiming a run.

## Staging and commits

- Prefer `git add <paths>` over `git add -A`.
- Before committing, `git status --short` must contain only the files the task
  is about. A file you did not touch belongs to someone else.
- Commit messages name what changed; a docs-only commit carries no code.

## Sequence for shared work

1. The parent plans and spawns one child for the independent survey.
2. The child reports; the parent verifies the central claim.
3. The parent builds, installs, commits and pushes - one owner per resource.
4. Restore any global state at the end.

## When a collision has happened

- Say which commit contains another agent's changes, which test was
  interrupted, which result is stale.
- Fix the history without dropping the other agent's code.
- Re-run the interrupted check alone before calling it done.
