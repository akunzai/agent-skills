# Templates & Formatting for `AGENTS.md`

Starter skeletons only. Fill every placeholder from repo evidence. Skip
init-script dumps. https://agents.md/ is the format: plain Markdown acting as
an index. Keep the root file near 100 lines; a pointer table may run past it.

## 1. Root starter

```markdown
# [Project Name] Developer Guidelines

This is a <one-sentence project description>.

This project uses <package manager>.

## Commands
- <only non-standard or expensive-to-discover commands, e.g. a single-test invocation>

## Pointers
- Domain schemas: `src/types/index.ts`
- Gold-standard test: `tests/example.spec.ts`
- <Domain> conventions: `docs/<domain>.md`
```

Omit the package-manager line when it is the ecosystem default. Omit a
lessons-learned pointer until a topic file exists. No Prevent Recurrence
section: the `reflect` skill holds that procedure.
Language-specific rules belong in `docs/<domain>.md`, reached by a
light-touch index pointer.

Code style bullets belong here only when a nearby file or config proves them.

## 2. Monorepo hierarchy

Use the root file for repository-wide policy, shared references, cross-package
and completion criteria. A nested file belongs only at an
autonomous package or app boundary; it is not a required file in every
directory.

Root file — repo-wide facts only:

```markdown
This is a monorepo of <services>.
This project uses <workspace tool>.

When work is contained in an autonomous package, read its nearest AGENTS.md
for local guidance.

## Cross-package completion
- When changing a shared contract, validate every affected consumer.
```

Package file — only its local decisions:

```markdown
This package is a <one-sentence description>.

## Commands
- <a non-standard or costly-to-discover package command>

## Local invariants
- <a non-derivable constraint that differs from the root>

## Completion
- <the package-specific evidence required before work is done>
```

Do not copy root rules or shared `docs/` pointers into the package file. Do not create an empty package file that only redirects to the
root. Omit the Commands section when package configuration is enough; repeat
the package manager only when it differs from the root or ancestors do not load.
A subtree gets a deeper `AGENTS.md` only for a durable local decision (for
example, generated code or a security boundary). A package that can be cloned
or assigned independently needs a standalone root `AGENTS.md`.

## 3. Claude Code

For Claude-specific local instructions, use a regular sibling `CLAUDE.md` that
imports the local file (compatibility rules: SKILL.md step 2):

```markdown
@AGENTS.md

## Claude Code
- <a Claude-specific local instruction>
```

Import only the sibling `AGENTS.md` from a nested `CLAUDE.md`: Claude Code
loads the `CLAUDE.md` hierarchy, so a parent import repeats root instructions.

## 4. Pointers

Two shapes, both with backtick paths. Do not write `@path` in `AGENTS.md`
or in `docs/agents/*.md`: Copilot CLI and Claude Code expand it — every
turn from `AGENTS.md`, and when a domain doc is read. VS Code Copilot Chat
and opencode leave it as inert text. Do not use Markdown links in
`AGENTS.md`: VS Code may auto-include them. Markdown links in a domain
doc are fine. The exception is `@AGENTS.md` at the top of a regular
sibling `CLAUDE.md` — Claude Code's include, not an AGENTS.md pointer.

Occasion, when the document has a distinct branch:

```markdown
- When deploying, read `docs/deploy.md`
```

Index, when there is no independent branch:

```markdown
- Gold-standard test: `tests/example.spec.ts`
```

A domain doc may itself point deeper, still with backtick paths.

On audit, an `@` followed by a repo-relative path in `AGENTS.md` or
`docs/agents/*.md` is a finding. Propose the matching shape in
`AGENTS.md`; in a domain doc, a backtick path. Leave `@me`, npm scopes,
and `owner/action@vN` alone.

## 5. Gotcha entry shape

A topic file is `reflect`'s last tier: written only when no check or code site
can hold the lesson, and only after the user confirms it. Tag the entry with
the version, OS, or env flag it depends on, so it can be pruned once that is
gone.

```markdown
- [Node 20+] Running `npm test` without `--forceExit` hangs in CI due to an unclosed DB connection in `src/db/client.ts`.
```

Then add one pointer from the root file:

```markdown
- Lessons Learned: `docs/agents/lessons-learned.md`
```
