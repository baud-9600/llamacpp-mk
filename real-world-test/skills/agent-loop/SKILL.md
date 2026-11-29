---
name: Agent loop for small models
description: Use before the first tool call and after every tool result; keeps a small local model in a short, explicit loop with one action per turn, a visible goal and a hard stop.
---

# Agent loop for small models

Work in short turns. The context window is small: one fact per turn, one
action per turn.

## This server

Every turn re-reads the context; the first token can take 1-2 minutes. Batch
related commands into one shell call. Read one value, not a whole file. Write
the first artifact early.

## Before every tool call

Write two lines:

```
Goal: <the task, copied from the prompt>
Next: <one command or one read>
```

Then make exactly one tool call. Make it a complete step; a shell call may
contain several commands joined with `&&` or `;`.

## After every tool result

1. Read the result.
2. If it answered the question, record the fact in one line and choose the next
   action.
3. If it failed, read the first error line and change one thing: path, flag,
   package or command. Write a new command; do not copy the failed one.
4. After three failures of the same step, stop and report the exact command and
   the error line.

Only output produced by a tool counts. Never write a tool result yourself.

## Keep the context small

- Ask for `tail -n 60`, a count, or one field. Never print a whole file or log.
- Read a file once. If you need it again, use the fact you recorded.
- Do not paste long output into your answer; quote one line.
- When the result is large, keep the path and the one value you needed.

## Finish

Done means every success criterion is checked. Write the final report and
stop. Do not start extra work and do not "improve" files that already pass.
