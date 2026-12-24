# Pull requests

Write PR titles, descriptions, and comments in **English**. **Git commit
messages are English**, imperative, subject under 72 characters — they live in
history and get searched by tooling. This file itself stays English throughout,
sample blocks included.

This repo's `.github/pull_request_template.md` is authoritative on structure.
What follows only adds what it does not say; the checks behind its checklist
are in `docs/agents/verification.md`.

## Preparing

- Work on a feature branch. Never prepare a request from the default branch.
  Name it with a prefix (`feat/`, `fix/`, `docs/`, `ci/`, `refactor/`,
  `test/`, `chore/`): `pr-labeler.yml` turns it into the label that files the
  change under a heading in the release notes.
- Write a concise, plain-language title; a Conventional Commit prefix is not
  required. Set `breaking` or `plugin-breaking` explicitly when applicable;
  title edits without a prefix preserve these release labels.
- Link the issue in the template's Related Issue section (`Closes #<n>`). If
  there is no tracked issue, drop the section — never leave an unlinked
  `Closes #` or empty issue marker.
- **Do not open a request, draft included, without the developer asking.**
- A request built on another one that has not merged yet targets that
  request's branch, says in its opening which request merges first, and is
  retargeted to the default branch once that one merges.

## Description shape

In this order, so a reviewer finds each part in the same place; the first two
go in the template's Description section:

1. A plain-language opening, without a heading: what changed and why, as a reviewer who did
   not write it would need it.
2. A visual the forge renders inline, chosen by what changed:

   | Change | Visual |
   | --- | --- |
   | Flow or state transition | Mermaid `flowchart` / `stateDiagram` |
   | Cross-service or API interaction | Mermaid `sequenceDiagram` |
   | Data model | Mermaid `erDiagram` |
   | Appearance | Before/after screenshots |
   | Multi-step interaction | Short recording |
   | Shell script or skill prose only | None; test output instead |
   | Build, packaging or dependencies | None; a before/after inventory of the built output instead |

   Pair before and after. At most one diagram unless it is such a pair.

   In a Mermaid label, write a path parameter as `:id`, not `{id}` — `{}`
   opens a rhombus node and fails the parse — and break lines with `<br/>`,
   not `\n`, which is not a line break inside a quoted label.

   No personally identifiable information in any attachment — `docs/agents/verification.md`
   holds the capture rules.

   Upload the file with the repeatable `--attach` flag —
   `gh pr create --attach './after.png#After'`, and the same flag on
   `gh pr edit|comment`. Alt text follows the path after `#`, and a path the
   body already references as `![alt](./after.png)` is rewritten to point at
   the uploaded asset. After opening the request, read the description back and check that no
   local path is left. Only when capture is genuinely impossible, leave a named
   placeholder comment such as `<!-- recording pending: hook firing on Stop -->`.
3. The template's `## Risk`: the risk tier and its reason, and for some changes
   what covers the risk (Risk section, below).
4. The template's `## Verification`: what was verified and the result, in a few
   lines or one table, then what was not verified and why. The commands go in
   the trailer.
5. After the checklist, a collapsed technical trailer holding implementation
   notes, the commands behind the verification, and lessons learned. A
   recording or screenshot stays in the visual above, even when it is the
   verification evidence. Skip affected paths — the forge's own diff view
   already shows those.

## Commits

- Atomic: one concern per commit. A skill edit and an unrelated CI fix are two
  commits, not one.
- Commit subjects use a Conventional Commit type and the relevant skill or
  plugin scope (`fix(agents-memory): …`, `ci(waza): …`). Repo-wide changes omit
  the scope (`docs: …`). Choose this independently of the PR title.
- `tidy-commits` cleans WIP noise before the request is opened.

## Risk section

### Risk tier

Every request has a `## Risk` section. Its first line is the tier and the
reason, set by what the change touches, not by who wrote it, such as
`**Low** — fixes a typo in docs/evals/waza.md`. For most requests that line is
the whole section. With one
maintainer there is no second reviewer to give a higher tier a meaning.

| Tier | The change touches |
| --- | --- |
| Low | Documentation or tests only. A `SKILL.md` description or trigger list is behaviour, never Low |
| Medium | Any other behaviour, any always-human path, or what a plain `git revert` would not undo, which also states what covers the risk |

**Always-human paths**: `.github/workflows/`, `scripts/sign-skills.sh`,
`.skillspector-baseline.yaml` (it suppresses security findings), the
`[tools]` pins in `mise.toml`, and `SECURITY.md`. A change touching one is
never Low.

**Enforced by the forge**: nothing yet. There is no `CODEOWNERS`, and the
default branch's rules block only deletion and non-fast-forward pushes. The
tier names the risk; it does not add a required approval.

An agent's or bot's approval never counts as a person's. On a request an
agent wrote, the person who directed the agent is its accountable author.

### What covers the risk

Only when a plain `git revert` would not undo the change or an external
consumer is affected, add these three points under the tier line, not in a
section of their own. A known risk is mergeable when evidence and a
mitigation cover it:

- **Impact**: what could go wrong and who notices — which users, consumers, or
  downstream systems — and how soon.
- **Evidence**: the tests, CI jobs, smoke output, or staging check that
  exercise the risky path. Confirm a CI job actually ran on this change; a
  job skipped by a path filter is no evidence.
- **Mitigation**: what limits the damage — a backup and restore path, a
  feature flag, a staged rollout, or written confirmation from whoever runs
  an external dependency.

With neither evidence nor mitigation, say so and keep the request a draft.

## Tests land with the behaviour

- **Product logic**: `skills/*/scripts/`, `plugins/*/scripts/`, `scripts/`,
  `evals/*.sh`. A change here lands in the same request with a test under
  `tests/` that actually runs the script and asserts its exit code and output,
  registered in `.github/workflows/tests.yml`.
- **Skill prose** (`skills/*/SKILL.md`): structure is checked by
  `mise run lint-skills`; behaviour is a Waza suite under `evals/<skill>/`.
  Do not add grep-the-SKILL.md phrase locks. New coverage widens an existing
  suite's own task prompt rather than adding a second task — see
  `docs/evals/waza.md` for why.
- **Exempt**: `README.md`, `docs/`, `CONTRIBUTING.md`, `.github/ISSUE_TEMPLATE/`,
  and dependency bumps with no behaviour change.
- **Structurally untestable** code is declared in the description, naming what
  covers it instead.

No coverage threshold. The reviewer judges whether the new behaviour is
actually exercised.

## Version bumps ship the change

A shipped file that changes without a `version` bump never reaches an
installed user (`docs/agents/harnesses.md` has each runtime's update key). Any
change under `plugins/<name>/` bumps that plugin's `.claude-plugin/plugin.json`,
`.codex-plugin/plugin.json`, and root `plugin.json` (Antigravity) where it
exists, all kept equal. `tests/plugin-version-bump.sh`
enforces the bump. Semver rules are in `CONTRIBUTING.md`. Catalog skills under
`skills/` are not marketplace plugins and do not bump a version.

A new or renamed skill also updates `README.md` and the `skills` array in
root `.claude-plugin/plugin.json`; `tests/skill-catalog-sync.sh` enforces that.

## Review readiness

Nothing unverified enters review. Two orders satisfy that:

- **Default**: run the gate locally per `docs/agents/verification.md`, then open
  the request with the evidence.
- **A Waza-covered skill**: also run that skill's suite locally
  (`mise run waza -- <skill>`) and quote the result. The PR workflow runs it
  again as a backstop.
- **When the local suite cannot run** (no `OPENROUTER_API_KEY`), open the
  request as a draft (`gh pr create --draft`), let
  `.github/workflows/waza-eval.yml` run, attach evidence citing the run id and
  the commit SHA, then mark it ready. A run the workflow skipped for a missing
  key is not a pass; say so.

The description's `## Verification` section states which paths were verified
and which were not, with the reason.
