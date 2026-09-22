# AGENTS.md

Review comments attached to source, held as repository state that Neovim and coding agents read
independently. Neither side owns the review; the filesystem is the protocol.

This file is the working brief for anyone — human or agent — changing the plugin. For using it, see
[README.md](README.md); for an agent *addressing* remarks in some other repository, see
[`skills/remarks`](skills/remarks/SKILL.md).

## The state

`.remarks/` at the worktree root, mirroring the source tree, one JSON file per source file:

```
.remarks/
  src/
    invoice.ts.json            ← [ {…}, {…} ], one remark per entry
    billing/charge.ts.json
```

Untracked. A remark records what the reviewer was looking at:

```json
{"id":"0895a2","file":"src/invoice.ts","line":84,"end_line":84,"branch":"billing","commit":"7c386a3",
 "created_at":"2026-09-22T12:27:48Z","comment":"Why are we bypassing normalization here?",
 "snapshot":["  const result = calculateInvoice(raw)"]}
```

`comment` is what was written; `snapshot` is what it was written about.

### Drift

`line` is a hint, not an anchor. The agent edits these files between a remark being written and
being read, so `snapshot` is what actually locates it — the nearest place that text still appears
wins, and a remark whose snapshot has gone is drawn as uncertain rather than pointing confidently
at the wrong code.

Source that is not UTF-8 is repaired on the way in, rather than written as a byte no JSON reader
but Neovim will accept. Such a snapshot no longer matches its file, so the remark draws as
uncertain — which is the honest answer.

The snapshot is captured from the *buffer*, not from disk: it should record what the reviewer had
in front of them. A modified buffer therefore yields a snapshot that will not match the file, and
`locate` reports that as uncertain by design.

### Provenance

`branch` and `commit` are where the work stood when the remark was written. An interactive rebase
detaches HEAD, so `branch` comes from the rebase's own `head-name` — a remark left against the
third commit of a rebase still names the branch being replayed, while `commit` names the commit
under the knife.

History moves underneath a remark. Read both as provenance, never as coordinates.

## The CLI

`nvim -l` against `lua/remarks/main.lua`, run through a wrapper on `PATH`. `--clean` keeps it to
~35ms and keeps shada out of it; `main.lua` puts the plugin on `package.path` itself rather than
relying on a runtimepath it has not got under `--clean`.

```bash
remarks add <file>:<line>[-<end>] [text]   # text on stdin if omitted
remarks list [--file <path>] [--json]
remarks show <id> [--json]
remarks resolve <id>                       # by id or unique prefix
remarks clear [--file <path>]
```

There is one lifecycle state: a remark exists until it is deleted. `list` is therefore also the
list of outstanding remarks, and `resolve` is a delete that happens to be addressed by id.

`--json` carries `current_line` and `located` alongside the recorded `line`, so an agent acting on
stale coordinates has to ignore the answer rather than merely fail to ask.

Note that `print` under `nvim -l` goes through the message system, which headless Neovim writes to
stderr — a piped `remarks list --json` would arrive empty. Everything the caller is meant to read
goes to stdout directly via `io.stdout`.

## The archive

A remark removed through the CLI is appended to
`${XDG_DATA_HOME:-~/.local/share}/remarks/<YYYY-MM>.jsonl` before it goes — the same record, plus
the `repository` it was written against, so worktrees of one project gather under one name.

The CLI is the agent's interface, so a remark that leaves through it left because it was addressed.
A remark deleted in the editor is one the author is taking back, and taking something back leaves
no trace. **Nothing on the Neovim side ever writes to the archive.** `:RemarkDelete` and
`:RemarkClear` are unarchived, deliberately.

One file per month, append-only, outside every repository. [`skills/remarks-retro`](skills/remarks-retro/SKILL.md)
is what reads it back.

## Architecture

The module is `remarks`, matching the plugin name — so lazy.nvim's `opts = {}` resolves to
`require("remarks").setup(opts)` without a `config` function.

| Module | Responsibility |
|---|---|
| `remarks/store.lua` | the format: repository root, paths, read/write, `locate`. Shared by both sides, so they cannot disagree |
| `remarks/cli.lua` | argument parsing and output for `nvim -l`. The agent's whole interface |
| `remarks/main.lua` | `nvim -l` entry point; bootstraps `package.path` under `--clean` |
| `remarks/init.lua` | editor lifecycle: `setup`, commands, buffer refresh, the `fs_event` watcher |
| `remarks/config.lua` | defaults and the merge. Editor only — the CLI never reads it |
| `remarks/author.lua` | the authoring box (`Snacks.win`, falling back to `vim.ui.input`) |
| `remarks/render.lua` | extmarks, signs, highlight groups |
| `remarks/archive.lua` | the append-on-resolve path. CLI only |

Invariants worth keeping:

- **Every mutation is a whole-file write.** That is what lets an agent resolve a remark while the
  author is looking at it, and have the remark simply disappear.
- **`store.lua` is the only thing that knows the format.** The editor and the CLI must never grow
  separate readers.
- **The watcher does not reason about which file moved.** FSEvents on macOS is not dependable
  enough for that; any event means "something changed, draw it again", and a full redraw of the
  visible buffers is cheap. `FocusGained` also runs `:checktime`, because the source under a remark
  goes stale at exactly the moment the remark does.
- **One watcher per repository**, kept until the editor exits. Buffers come and go; the directory
  they all read from does not.
- **Buffers load their own remarks** on `BufReadPost`/`BufWinEnter`, so repository size is
  irrelevant.
- **`config.options` is populated at load, not at `setup`.** `render` and `author` read it directly,
  so they behave whether or not `setup` was ever called — and the CLI, which never calls `setup`,
  never has to care.
- **The config surface stays small.** Anything that changes what a remark *is*, or how the two sides
  agree about it, is the protocol and does not get an option.

## Tests

[mini.test](https://github.com/echasnovski/mini.nvim), against a headless Neovim.

```bash
make test
make test_file FILE=tests/test_store.lua
```
