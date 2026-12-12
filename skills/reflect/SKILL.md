---
name: reflect
description: >-
  Reflect on a mistake and turn its lesson into a check, a comment at the
  site, or a doc line, so the next agent cannot repeat it. Use when the user
  corrects you or rejects your approach, when a mistake repeats, when solving
  a problem turns up a gotcha, or to audit a repo's agent-facing text.
license: MIT
metadata:
  capabilities: shell, edits-agent-instructions, reads-transcripts
---

# Reflect

A **lesson** sticks only where the next agent cannot miss it. Prose is the
weakest place: the mistakes worth reflecting on are mostly ones a written rule
already forbade. So turn each lesson into the strongest **enforcer** that
reaches the next victim, and delete the prose it replaces.

Two modes: **incident** (a correction or a gotcha, in the middle of work) and
**audit** (the whole repo, only when the user asks). For a retrospective of a
whole session, the `retro` skill covers that, where installed.

## Incident

Finish the correction the user asked for first. Reflect afterwards, at the end
of the same reply, in a few lines.

1. **Evidence.** Reread the turns where the mistake happened; do not reflect
   from memory. When the class may span sessions, search past sessions too
   (AgentsView, where installed). Name the mistake class in one generic line.
2. **Next victim.** Name who repeats it, in which file, on what change. If
   nobody would, or the case fails a gate in
   [references/gates.md](references/gates.md), stop here: one line saying so,
   or nothing.
3. **Existing rule.** Search the instructions loaded this session (the
   `AGENTS.md` chain, rule files, global and personal instruction files, skill
   descriptions) for a rule that already covers it. If one exists, the lesson
   is why it failed, and the fix targets that cause, never a second copy:
   - **Overridden**: another rule pulls the other way. Resolve the conflict.
   - **Out of reach**: it lives in a file this agent or harness never loads,
     or behind a pointer whose wording did not fire. Move it or sharpen the
     pointer.
   - **Weak wording**: vague, a no-op, or a ban with no positive target.
     Rewrite it.
   - **Buried**: lost in a long file. Push the neighbours down behind
     pointers.
   - **Unenforceable as prose**: it keeps failing however it is worded.
     Promote it to a check (step 4).
4. **Enforcer.** Offer the first tier that reaches the next victim, and only
   that one:
   - **Check**: a test, lint rule, type, assertion, CI job, or hook script.
     First read the repo's own check commands (package or task-runner scripts,
     CI workflows): an existing check that is unwired or broken is the finding,
     and a repo with no guardrail at all is one too. The check must go **red**
     on the original mistake; run it to show that where it is cheap. Quote its
     size and the files it touches.
   - **Site comment**: at the declaration, constant, or config the next change
     must touch. Cross-reference from other sites rather than restating it.
   - **Doc line**: only for what no site owns (environment, toolchain, CI, a
     process spanning files). Say in one sentence why the tiers above cannot
     hold it. Put a judgement rule a reviewer can apply where the review stage
     reads it, not in the root instructions the implementer carries on every
     turn. Otherwise merge into an existing topic doc, or create
     `docs/agents/<topic>.md` with a backtick-path pointer from `AGENTS.md`. A
     personal habit belongs in the user's personal instruction file, not the
     repo.
5. **Prune.** Before writing to a doc, read the whole file and propose
   deleting the entries that fail a prune gate alongside your addition. A check
   you add retires the prose it enforces.
6. **Propose.** End the reply with the class, the cause when a rule already
   existed, and the one change with its files and size. Edit only after the
   user confirms.

Done when one proposal is in front of the user, or no next victim survived
the gates.

## Audit

Run only when the user asks for it.

1. **Inventory.** List every agent-facing text file with its byte size: the
   `AGENTS.md` / `CLAUDE.md` chain, rule files, skills, review standards, and
   docs reached by a pointer. Read the repo's check commands and CI workflows.
2. **Classify.** Sort every claim into one bucket:
   - **Restates** code, config, scripts, or the tree: delete it; the
     environment is the source of truth.
   - **Enforceable**: convert it into a check that goes red on a violation,
     then delete the prose.
   - **Judgement**: keep it only if concise, placed where its reader (the
     implementer or the reviewer) loads it.
   Also flag no-ops, contradictions, unwired or broken checks, a missing
   guardrail, **tool economy** (expensive or repeated tool calls a script or
   command could replace), and **information access** (logs, services, or
   outputs the agent cannot see but needs).
3. **Report.** Order findings by severity. Give the classification and a
   proposed diff, and edit only after the user confirms. State that the
   judgement text you kept is a hypothesis: no ablation tested whether it
   changes behaviour.

Done when every inventoried file is accounted for in the report.

## Companions

Each is optional; skip its step where it is not installed.

- `writing-for-agents`: style for any doc line you write.
- AgentsView (`agentsview-finding-history`): evidence from past sessions.
- `retro`: a retrospective of a whole session.
