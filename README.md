# remarks.nvim 💬

**Talk to your coding agent where the code is.**

Select something. Say what you think about it. The agent reads it, answers it in the code, and
takes the note away. No inline chat or markdown references to files and line numbers, no describing 
from memory the thing you are both looking at.

```
    ┌ 💬 Why are we bypassing normalization here?
    │
 84 │   const result = calculateInvoice(raw)
```

## ✨ Why

I wantned to _pair_ on the code during development, and local review.
A remark is written against the thing itself and stays there:

- **Durable** — it lives in the repository, not in a chat log. Close the editor, come back
  tomorrow, switch agents. It is still there, still attached.
- **Accessible to both of you** — the editor renders; the agent reads the same files through
  a CLI. Neither side owns the review.
- **Ergonomic** — one keystroke from a visual selection to a note. 
- **Contextual to a commit** — remarks carry the branch and commit they were written against, so a
  rebase becomes something you can curate and steer, note by note, rather than replay blind.
- *Goldmine of context!* - these remarks contain your vibe and direction, use a remark-retro to surface trends

And it is a way to *spelunk*: wander the code, leave remarks as you go, and hand the agent a
populated context before a single line of new work is written.

## 🔭 What it is not

Not a PR client. Not a diff viewer. Not a threading model, a review state machine, or a GitHub
integration. A remark exists until it is deleted — that is the entire lifecycle.

What is still standing when the agent finishes is what it did not do. That turns out to be enough.

## 📦 Installation

With [lazy.nvim](https://github.com/folke/lazy.nvim):

```lua
{
  "kizza/remarks.nvim",
  event = "VeryLazy",
  opts = {},
}
```

Then put the CLI on `PATH` so agents and hooks can reach it:

```bash
cat > ~/.local/bin/remarks <<'EOF'
#!/usr/bin/env bash
exec nvim --clean -l ~/.local/share/nvim/lazy/remarks.nvim/lua/remarks/main.lua "$@"
EOF
chmod +x ~/.local/bin/remarks
```

Remarks are worktree-local and untracked — add `.remarks/` to your global gitignore.

Requires Neovim ≥ 0.10. Uses [Snacks](https://github.com/folke/snacks.nvim) for the authoring box
when it is available, and `vim.ui.input` when it is not.

## ⌨️ You, in Neovim

| Command | Action |
|---|---|
| `:Remark` | remark on the current line, or the visual selection |
| `:Remarks` | send every remark to the quickfix list — `]q`/`[q` walks the review |
| `:RemarkDelete` | take back the remark under the cursor |
| `:RemarkClear` | take back every remark in the repository |
| `:RemarkRefresh` | redraw from disk |

Worth binding the first two:

```lua
vim.keymap.set({ "n", "v" }, "<leader>gr", "<Cmd>Remark<CR>")
vim.keymap.set("n", "<leader>gR", "<Cmd>Remarks<CR>")
```

Remarks draw as virtual lines above the code they are about, with a gutter sign and a faint wash
over the range. A watcher on `.remarks/` redraws on change, so a remark the agent resolves vanishes
while you are looking at it.

## 🎛️ Configuration

There is almost none, on purpose. Where remarks live, what the commands are called and how a remark
reads back are the protocol, not preferences — the two things a colourscheme and a screen size can
legitimately disagree about, and who is writing, are these:

```lua
opts = {
  author = "robin", -- defaults to the first word of git's user.name, in lower case
  signs = {
    located = "🤔",
    uncertain = "❓",
  },
  window = {
    height = 5,
    width = 0.5,
  },
}
```

`signs = false` turns the gutter off and leaves the virtual lines. Colours are not options —
`RemarkText`, `RemarkRail`, `RemarkSign`, `RemarkRange` and `RemarkUncertain` are defined as links,
so your colourscheme takes them over without the plugin knowing about your palette.

## 🤖 Them, on the command line

```bash
remarks list                               # the outstanding review
remarks show <id>                          # one remark in full
remarks resolve <id> --with changed "…"    # changed, answered, declined or stale — take it away
remarks add src/invoice.ts:84-91 "…"       # agents can remark back
remarks add --about pr --number 12 "…"     # or on a pull request, a commit or a project
remarks archived --since 2026-09-01        # what has been resolved
```

A remark says who made it: you, from the editor; an agent, from the command line; or an agent
recording what you said in conversation, with `--author robin --model human`. `add` refuses text that
looks like a credential.

`--json` on `list` and `show` adds `current_line` and `located`, so an agent working from stale
coordinates has to ignore the answer rather than merely fail to ask.

Ship the protocol with the plugin: [`skills/remarks`](skills/remarks/SKILL.md) is a Claude Code
skill covering the CLI and how to read a remark the code has drifted out from under.

## 📜 The archive

Every remark an agent resolves is kept — appended to a monthly JSONL outside every repository
before it goes. A remark you delete yourself you are taking back, and taking something back leaves
no trace.

So the file fills with only the notes that were *answered*: the objection, the code that provoked it
and how it was resolved, side by side, a few hundred times over, across everything you have worked on.

A year of review is one `remarks archived`. And what the two of you kept coming back to — the thing
you said eleven times in eleven repositories — is a truer account of how you want code written than
any style guide you would sit down and author.

[`skills/remarks-retro`](skills/remarks-retro/SKILL.md) reads that archive back: group what
keeps being said, find why it still has to be, and make the smallest change that would stop it — so the
review that shaped one branch starts shaping the next one before it is written.

Remarks from before they had an author are still read. To rewrite them in the present shape, keeping
each original beside its rewrite:

```bash
nvim --clean -l scripts/migrate_to_about.lua <directories with .remarks/ folders>
```

## 🧪 Tests

```bash
make test
```

## 🔧 Under the hood

`.remarks/` at the worktree root, mirroring the source tree, one JSON file per source file. Neovim
and the CLI read and write the same files through the same module — the filesystem is the protocol,
and behind the scenes the CLI is just `nvim -l` against it, one source of truth for both of you.

Format, drift handling and architecture are in [AGENTS.md](AGENTS.md).
