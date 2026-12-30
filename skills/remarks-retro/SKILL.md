---
name: remarks-retro
description: >
  Read back the remarks archive — every resolved review comment and recorded correction, across every
  repository — find what keeps having to be said, diagnose why, and make the smallest change to the
  agent instructions, a skill, a test or a linter that would stop it. Use when asked what the remarks
  say, what to fold back into the agent instructions, whether the last retro's changes worked, or for
  a retro over any period of review.
---

# Remarks retro

The same few things are said over and over, and most are already written down somewhere. Finding the
rule is where the work begins: a rule that is written and still broken has failed for a reason, and
writing it again, harder, fixes almost none of them.

One remark is evidence, not a rule. The exception is a business rule or invariant, which goes to a test
or the repository's own documentation as soon as it is known.

**A retro must not make the guidance longer overall.** If it has to, say so at the top of the proposal.

## 1. Read every remark since the last retro

Open `${XDG_DATA_HOME:-~/.local/share}/remarks/retro.md` first: its last section says where this period
starts, and its open checks are marked against this period before anything else (step 5).

```bash
remarks archived --since 2026-09-01          # who, about what, how it was resolved, and the text
remarks archived --since 2026-09-01 --json   # adds the snapshots, for jq
```

Read all of it before counting. A search for a theme you expect finds only that theme.

- **Author** says whose view it is. The human's own remarks weigh most; `agent` and `reviewer` are
  agents. No author means it predates the field: treat it as review of unknown origin.
- **Resolution** says what came of it:

  | Pattern | Suggests |
  |---|---|
  | a reviewer's remarks repeatedly `declined` | a reviewer to calibrate; the messages say how |
  | the same remark repeatedly `changed` | a missing rule, or one that is not working |
  | repeatedly `answered` | something the code or its documentation should say |
  | repeatedly `stale` | review arriving too late, or on work still moving |

- An agent wrote the resolution. Before acting on a group, read what actually landed.
- Many comments are dictated. Read them for intent.

## 2. Group by intent

Group on what was being asked for, not on the file or topic: "say the side effect in the method's
name" and "a predicate ends in `?`" are two groups, though both are about naming.

Count contexts, not remarks. Eight on one file in one sitting are one objection. Several branches or
repositories make a standing disagreement; several files on one branch make a habit to watch.

For each group, show the remarks as evidence and **say in one sentence what they have in common**. Then
stop. The person corrects that sentence before anything is proposed, because every later step rests on
it. Say which groups you set aside; three acted on well beat eleven noted.

## 3. Propose the first change that works

Find the existing rule, if there is one, and why it failed:

| Why a written rule still fails | Tell it by | What helps |
|---|---|---|
| **Never stated** | searching the instructions finds nothing | the ladder below, from the top |
| **Not in the room** | the rule lives in a skill or repository that was not loaded for this work | routing: the skill's description, or a file that always loads |
| **Stated as taste** | you cannot turn it into a check to run before writing the line | put that check next to the principle |
| **No counter-example** | the snapshots would pass a sincere reading of the rule | a before-and-after of what was actually written |
| **Outvoted by the file** | the neighbouring code does what the remark objects to | rank the two, state the exception, or fix the code |
| **Crowded out** | other clear rules in the same file are being broken too | delete, until what is left stands out |

If none fits, say so. A wrong diagnosis produces a change that cannot work and is then believed.

Then take the first rung that would have prevented the remarks:

1. **Drop it.** The objection no longer matters, or the rule causing it should go.
2. **Automate it.** A test, a linter or a script does not need remembering.
3. **Add an example** beside the existing rule: a short before-and-after diff.
4. **Sharpen the wording** of the rule.
5. **Replace or merge** rules that overlap or pull against each other.
6. **Add a rule**, saying why the first five do not work.

An example in the shape that works:

```diff
- # its currency comes from its order's
  delegate :currency, to: :order
```

Take the shape from the shortest snapshot and invent everything in it. Real names, a dictated
quotation or someone's code never go into guidance or `retro.md`.

Put a rule in the narrowest place that covers every context it recurred in. A repository's vocabulary
belongs in that repository, never in global instructions.

## 4. Look for guidance to remove

Look for rules that a test or linter now enforces, that repeat or contradict another, or that describe
something gone. No recent remarks is not a reason to remove a rule: it may be the reason there are none.

## 5. Show one diff per group, then record it

For each group, show the sentence, the diagnosis, the rung and why the ones above it do not work, the
diff in the voice of the file it lands in, what it takes out, and a check. Give the net change in words
across all of them. Apply only what is approved.

Then append a section to `retro.md`: the period, and one row per change.

| Objection | Contexts | Why it failed | Change, and where | Check |
|---|---|---|---|---|
| comments restate the code | 6 branches | no counter-example | example, global instructions | at most one branch next period |

The check is a claim the next period can prove wrong. Marking it:

- **Fewer, or gone:** it worked. Say so.
- **The same, or more:** the diagnosis was wrong. Choose a different one rather than rewording; a rule
  that was sharpened and still fails was usually not in the room, or was outvoted by the file.
- **No work of that kind this period:** leave it open.

Finish by reporting what changed and where, how the earlier checks came out, and what you left alone.
