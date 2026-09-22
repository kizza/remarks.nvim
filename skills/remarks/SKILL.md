---
name: remarks
description: >
  Read and address remarks — review comments left against the code in this repository, held in
  `.remarks/` and reached through the `remarks` CLI. Use whenever remarks are named, or when the
  user refers to comments, notes or questions they have left against the code: "address my
  remarks", "what did I leave you", "go through the review". Also use before calling a
  review-driven change finished, to check nothing was left standing.
---

# Remarks

A remark is a review comment against a file and a line of this repository — written in the editor,
read here. They live in `.remarks/`, untracked, one JSON file per source file, and the CLI is the
whole interface: do not read or write `.remarks/` directly.

```bash
remarks list [--file <path>] [--json]     # every outstanding remark
remarks show <id> [--json]                # one remark in full
remarks resolve <id>                      # delete it, by id or unique prefix
remarks add <file>:<line>[-<end>] [text]  # text on stdin if omitted
remarks clear [--file <path>]             # delete every remark
```

A remark exists until it is deleted; there is no other state. `list` is therefore the outstanding
review, and deleting is the only signal its author gets back.

Resolve each remark as you address it, rather than clearing the lot at the end. What is still
standing when you finish is what you did not do, which is the whole point of the protocol — and
everything removed through the CLI is kept, so a remark resolved without being addressed is a lie
that outlives the branch.

Remarks are how the human talks to you, not how you talk back. Report through the code you change
and the live conversation.

On the rare occasion you are asked to write one, start it with `Agent: `. Remarks carry no author,
so the prefix is the only way to tell yours from the human's.

## The author's own edits are signal

Remarks are not the whole review. Between leaving them, the author will often have edited the code
and the commits directly — a renamed example, an inline comment, an amended message — and left no
remark about it. Those edits are the review's strongest signal, and they are the code now.

- Before touching anything, diff the branch against the last state you produced (`git diff
  <your sha> <their sha>` for each commit; `git status` and `git diff` for the working tree). Read
  every change as a decision, however small.
- An inline comment the author added is kept, word for word; a spelling fix is the most you do to
  it. Code or wording they changed is the baseline — never fall back to your own earlier version, or
  to your sense of how it ought to read.
- When commits have to be rebuilt to fold a remark in, rebuild each one from *their* tree, not from
  yours, so nothing of theirs is lost in the rewrite.

## Reading one

`line` is where the remark was written, not where it points now. Take `current_line` from the JSON,
and check `located`: `false` means the recorded source has changed beyond recognition and the line
is only a hint — `snapshot` is the source the author had in front of them, and `comment` is what
they said about it.

`branch`, `commit` and `created_at` record where the work stood at the moment of writing. History
moves underneath a remark, so read them as provenance rather than as coordinates.
