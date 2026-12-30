---
name: remarks
description: >
  Read, address and record remarks — comments left against the code, a commit, a pull request or a
  project, reached through the `remarks` CLI. Use whenever remarks are named, or when the user refers
  to comments, notes or questions they have left against the code: "address my remarks", "what did I
  leave you", "go through the review". Use when the human corrects your approach or states a rule you
  did not have, to record it, and before calling a review-driven change finished, to check nothing
  was left standing.
---

# Remarks

A remark is a comment on a line of code, a commit, a pull request or a project. The CLI is the whole
interface: do not read or write `.remarks/` directly.

```bash
remarks list [--file <path>] [--json]          # every outstanding remark
remarks show <id> [--json]
remarks resolve <id> --with <type> ["message"] # changed, answered, declined (say why), stale
remarks add <file>:<line>[-<end>] "text"
remarks add --about commit [--commit SHA] "text"   # HEAD unless given; what to use before there is a pull request
remarks add --about pr --number N "text"
remarks add --about project --url URL "text"
```

A remark exists until it is resolved, so `list` is the outstanding review. Resolve each one as you
address it, not the lot at the end: what still stands when you finish is what you did not do. The
resolution is archived, so make it true.

## Adding one

- Pass `--model` with the model you are running, and your role as `--author` if you have one: a
  reviewer passes `reviewer`.
- **When the human corrects your approach, qualifies an assumption or states a rule you did not have,
  record it**: `remarks add --author <their name> --model human`, quoting them exactly, about the most
  precise thing you can work out. Outside code, `--snapshot` says in one line what they were reacting
  to. Resolve it once you have acted on it, as a separate command.
- Never record credentials, customer or personal details. Small code in a snapshot is fine.
- Your own report to the human is the code you change and the conversation, not a remark.

## The author's own edits are signal

Between leaving remarks, the author will often have edited the code and commits directly. Those edits
are the review's strongest signal, and they are the code now.

- Before touching anything, diff the branch against the last state you produced (`git diff
  <your sha> <their sha>` for each commit; `git status` and `git diff` for the working tree). Read
  every change as a decision.
- Keep an inline comment they added word for word, spelling fixes aside. Never fall back to your own
  earlier version of code or wording they changed.
- When rebuilding commits to fold a remark in, build each from *their* tree, not yours.

## Reading one

`about.line` is where the remark was written. For where it points now, take `current_line` from the
JSON and check `located`: `false` means the source has changed beyond recognition and the line is
only a hint — `about.snapshot` is what the author had in front of them.

`branch`, `commit` and `created_at` record where the work stood at the time. History moves underneath
a remark, so read them as provenance, not coordinates. No `author` means it predates the field.
