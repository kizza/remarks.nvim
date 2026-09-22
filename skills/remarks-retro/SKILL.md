---
name: remarks-retro
description: >
  Mine the remarks archive — every review comment ever resolved, across every repository, held as
  monthly JSONL under `${XDG_DATA_HOME:-~/.local/share}/remarks/` — for the objections that keep
  recurring, diagnose why each one still has to be made, and turn that into the smallest edit to
  `CLAUDE.md`, to a skill, or to a repository's own standards that would stop it being made again.
  Use when asked what the remarks say, what to fold back into the agent instructions, whether last
  month's edit worked, or for a retro over a month or a quarter of review.
---

# Remarks retro

The archive is a record of the same few objections being made over and over. Some of them have
never been written down anywhere. Most of them have — and are still being made anyway.

That second group is the point of this skill. A retro that reads a cluster, finds the matching line
in `CLAUDE.md`, and concludes *the standard exists but isn't landing* has done nothing: it has
restated the evidence and stopped where the work begins. An instruction that is written and
disobeyed has failed in one of a small number of specific ways, each of which calls for a different
edit — and writing the rule again, harder, fixes almost none of them.

So the output is not a themed summary. It is: for each recurring objection, a diagnosis of why it
recurs, one edit sized to that diagnosis, and a falsifiable claim about what the next month's
archive will look like if the edit worked.

## What you are reading

`${XDG_DATA_HOME:-~/.local/share}/remarks/<YYYY-MM>.jsonl` — one JSON object per line,
append-only, one file per month.

```json
{"id":"0895a2","repository":"invoicing","file":"src/invoice.ts","line":84,"end_line":84,
 "branch":"billing","commit":"7c386a3","created_at":"2026-09-22T12:27:48Z",
 "comment":"Why are we bypassing normalization here?",
 "snapshot":["  const result = calculateInvoice(raw)"]}
```

Read it directly. The `remarks` CLI owns `.remarks/` inside a repository; nothing but its resolve
path writes here, and nothing reads this file back.

Four things the archive does not hold, each of which shapes the method:

- **No resolved_at.** `created_at` is when the objection was written, not when it was answered. It
  is the only clock you have; treat it as the date of the objection.
- **No outcome.** A resolved remark means an agent removed it, not that it complied, and not that
  it agreed. Before acting on a cluster, read what actually landed: `git -C <repo> show
  <commit>:<file>` is the source the remark was written against, and the branch's later commits say
  what became of it.
- **Almost no praise.** Review writes down what is wrong. A standard assembled only from this file
  becomes a list of prohibitions with nothing to aim at, so write the rule as the thing to do.
- **Dictation.** Many comments are spoken, and arrive with the restarts and mistranscriptions
  intact. Read them for intent. Never quote one into a standard.

## 1. Take a window and read it whole

A month is the natural unit; a quarter is `cat`-ing three files. Read every comment in the window
before counting anything — the clusters are not visible from any one record, and a grep for a
keyword you already expect will only find the theme you brought with you.

```bash
jq -r '"\(.created_at[:10]) \(.branch) \(.file | split("/") | last):\(.line)  \(.comment | gsub("\n"; " / "))"' \
  ~/.local/share/remarks/2026-09.jsonl
```

## 2. Cluster by the objection, not by the file

Group on what was actually being asked for. "Name the side effect in the method name" and "a
boolean predicate ends in `?`" are two objections about naming, not one naming cluster; "this
comment doesn't earn its place" and "be explicit about the type in this `@param`" both concern
comments and are still two different rules.

Then calibrate, because raw counts lie in a specific way: **eight remarks on one file in one
sitting are one objection, not eight.** What counts is recurrence across contexts.

| Recurs across | Read it as | Do |
|---|---|---|
| one file, one branch | one objection, made thoroughly | nothing — note it and move on |
| several files, one branch | a habit within one piece of work | watch; act only if it also appeared last month |
| several branches, or several repositories | a standing disagreement about how code is written | diagnose and act |

Three clusters acted on well is a better retro than eleven noted. Rank by recurrence across
branches, take the top few, and say plainly which ones you set aside.

## 3. Diagnose why it is still being said

For each cluster you are acting on, first establish whether a standard for it already exists —
`~/.claude/CLAUDE.md`, `~/.claude/skills/*/SKILL.md`, and the repository's own `AGENTS.md` or
`CLAUDE.md` at the commit in question. Then find the failure mode. They are distinguishable, and
they take different edits.

**1 — Never stated.** No instruction covers it. The straightforward case, and the only one where
writing the rule is the whole job.
*Tell it by:* grep finds nothing on the topic.
*The edit:* state it once, in the narrowest place that covers every site it recurred in.

**2 — Not in the room.** The rule exists somewhere that was not loaded when the code was written:
a skill whose `description` does not match how the task was phrased, a repository's `AGENTS.md` in
a repository the agent was not working in, a standard that lives only in a worktree's checkout.
*Tell it by:* the cluster sits in one repository, or on tasks of one shape, while the rule lives
somewhere else. Check whether the owning skill would trigger on the words the work actually used.
*The edit:* routing, not wording — widen the skill's `description`, move the rule to the surface
that always loads, or hand it to a hook. Rewording a rule nobody read changes nothing.

**3 — Stated as taste.** The rule is true, well-put, and cannot be checked. "A comment earns its
place by carrying what the code cannot" tells an agent what to value, not how to decide whether
*this* comment qualifies — so it is agreed with and then not applied.
*Tell it by:* try to state the rule as a test the agent could run before writing the line. If you
cannot, neither could it.
*The edit:* add the decision procedure next to the principle. Keep the principle — it is why the
procedure is right — but make the sentence after it mechanical.

**4 — Stated without its counter-example.** The rule describes the good outcome, and the agent's
own default does not look to it like a violation. This is the commonest reason a well-written
standard fails, and the archive is the cure: `snapshot` is the counter-example the standard was
missing, produced by an agent that had already read the rule.
*Tell it by:* the snapshots in the cluster would pass a sincere reading of the existing rule.
*The edit:* an anti-example in the shape of the shortest snapshot, with the correction beside it.
The shape is the lesson, not the names: invent the class, method and domain words
(`OrdersTableComponent`, `Priceable`, `line_item`), because the standards are published and the
snapshot is someone's codebase.

**5 — Outvoted by the file.** The rule was in the room and lost to something closer: the
surrounding code's prevailing idiom, a framework convention, a linter, or another instruction that
pulls the other way. An agent weighs the file it is editing more heavily than a document it read an
hour ago, and it is usually right to.
*Tell it by:* read the snapshot's neighbours in the repository at that commit. If the file is full
of what the remark objects to, the agent was matching the file.
*The edit:* name the conflict in the standard and rank the two, or state the exception the rule is
missing, or fix the code that is teaching the wrong lesson. Do not simply assert the rule again.

**6 — Crowded out.** Well stated, loaded, testable, and still ignored, because it is one of eighty
rules and nothing in a document that long is salient.
*Tell it by:* `wc -l` the instruction surface. If the cluster's rule sits in a file where several
other well-written rules are also being violated in the same window, the file is the problem.
*The edit:* delete. Take out the rules with no remarks behind them to make room for the ones that
have earned their place. This is the only failure mode whose fix makes the instructions shorter,
and the only one an eager retro will never reach for.

If a cluster fits none of these, say so rather than forcing it. "Recurs, no diagnosis yet" is a
usable finding; a confident misdiagnosis produces an edit that cannot work and is then believed.

## 4. Size the edit, and name what it displaces

One edit per cluster. Each proposal carries four things:

- **Where it goes.** Global `CLAUDE.md` only for what holds in every repository and every language.
  Domain vocabulary — which word the business uses, what an internal model is called — belongs
  in that repository's own `AGENTS.md`, never globally; it is the fastest way to cause mode 6 for
  everything else.
- **The diff.** Written out, in the voice of the file it lands in. Not "consider adding guidance on
  naming".
- **What comes out.** Every retro that only adds moves every standard closer to mode 6. Name the
  lines the edit replaces, or a stale rule it lets you delete. If nothing comes out, say why the
  addition is worth the budget.
- **The check.** A falsifiable claim about the next window: *if this worked, the objection "don't
  make me think with the dates" appears zero times in October's spec remarks.* An edit without one
  cannot be marked next month, which means it will be rewritten from scratch instead of escalated.

## 5. Present before writing

Show the clusters — objection, recurrence and spread, diagnosis, proposed edit, what it displaces,
the check — and stop. Include the clusters you set aside and why. These files shape every future
session and some of them are committed where other people read them; none of them changes without
the author seeing the list first.

## 6. Record what was changed, so the next retro can mark it

Once the edits are approved, append a section to
`${XDG_DATA_HOME:-~/.local/share}/remarks/retro.md`: the window, and one row per edit — the
objection in a few words, its count and spread in that window, the diagnosed failure mode, where
the edit landed, and the check.

This file is what makes the next retro a measurement rather than a fresh opinion. Open it **first**
on every subsequent run and mark each open row against the new window before looking at anything
else:

- **Count down, or gone** — the edit worked. Say so; it is the only evidence that any of this
  works, and it tells you which failure mode you are good at spotting.
- **Count flat or up** — the edit failed, and re-wording it is the wrong response. The diagnosis
  was wrong: escalate to a different mode. An edit that failed as mode 3 or 4 is usually really
  mode 2 or 5 — the rule was never in the room, or it was losing to the file. The second failure
  of the same edit is strong evidence for mode 6.
- **No further work of that kind in the window** — no evidence either way. Leave it open.

## 7. Report

What was changed and where, what was marked from previous retros and how it moved, and the clusters
deliberately left alone. If a recurring objection was diagnosed as mode 2 or mode 5, say it plainly:
the instruction was not the problem, and the fix was to routing or to the code.

## Anti-patterns this skill exists to catch

- Concluding that a standard "exists but isn't coming through" and treating that as the finding.
  It is the beginning of the diagnosis, not the end of it.
- Counting one afternoon's thorough review of a single file as a trend.
- Restating an existing rule more emphatically. Emphasis is not a failure mode; nothing is fixed
  by adding "always" to a sentence that was already being read.
- Proposing eleven edits. The instruction surface is a budget, and a retro that spends it every
  month is the direct cause of mode 6 at the next one.
- Quoting a dictated remark verbatim into a standard, transcription artefacts and all.
- Copying a real name from any codebase on this machine into an example, a commit body or
  `retro.md`. Invent one in the same shape.
- Writing a repository's domain vocabulary into global `CLAUDE.md`.
- Acting on a cluster without checking what the agent actually committed. A resolved remark is not
  a complied-with remark.
- Adding without subtracting, every month, until nothing in the file is salient.
