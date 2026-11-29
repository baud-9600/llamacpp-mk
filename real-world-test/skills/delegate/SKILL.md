---
name: Delegate early
description: Use when a task needs more than a handful of tool calls, touches a whole repository, or means reading many files; hands one bounded task to a child session and keeps the parent context small.
---

# Delegate early

The parent's context is the resource that cannot be bought back. A child starts
empty, reads what it needs and returns one short report.

## Give work to a child when

- it is a survey: "find every place that ...", "which version is used ...".
- it is one self-contained investigation of a repository or a tree.
- it is a long read/build loop whose logs are worthless once green.

## Keep it when

- one command or one edit answers it.
- it needs the user's decision or touches a shared device.
- it is the final verification you must see yourself.

## Spawn

Call the `subagent` tool once per task:

```
subagent(agent="explore", description="<3-5 words>", prompt="<brief>")
```

Use `explore` for read-only surveys, `general` for a bounded task that also
writes. Use the same local model as the parent; do not pick another model.

The child cannot see this conversation. The brief must contain:

1. **Goal** - one question, one sentence.
2. **Scope** - absolute paths it owns; everything else is out of bounds.
3. **Facts** - host, user, jail, tree, tag, the commands that work. Omit what
   the child can read itself.
4. **Limits** - read-only or allowed writes; no other hosts; no config changes.
5. **Report** - at most 10 lines, `path:line - fact` or `command -> result`;
   write "not checked" instead of guessing.
6. **Stop** - report after the answer; do not continue into fixes.

## While it runs

- The tool returns a sessionID immediately. The child runs in the background.
- Then do one independent step that does not need the result, or end your
  turn. The report arrives as a background result.
- Do not invent the report. Do not start a second child while one is running.
- When the report arrives, use it. For a refinement, send a follow-up to the
  same sessionID instead of spawning a new child.

## Check the report

- Re-run one cheap command that proves the central claim: `git log -1`, `ls`,
  `poudriere status`.
- A report without any tool call is a guess; treat it as unverified.
- If the child found a wrong premise, take the finding and change the plan.

## Small-model rules

- One child at a time; a single local server serves parent and child from the
  same GPU. A child pays the same prefill, so use one only when the parent is
  blocked.
- One question per child. Split "inspect and port" into two tasks.
- Keep the brief short and numbered. The child has the same context limit; a
  long prompt leaves no room for files.
- Ask for the answer, not the transcript.
