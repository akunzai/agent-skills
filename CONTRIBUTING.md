# Contributing

Thank you for your interest in contributing to **agent-skills**! This guide
will help you get started.

Please read and follow our [Code of Conduct](CODE_OF_CONDUCT.md).

## Reporting Issues

- **Bugs** — open a [Bug Report](https://github.com/akunzai/agent-skills/issues/new?template=bug_report.yml).
- **Feature requests** — open a [Feature Request](https://github.com/akunzai/agent-skills/issues/new?template=feature_request.yml).
- **Security vulnerabilities** — see [SECURITY.md](SECURITY.md). Do **not**
  open a public issue.

## Development Setup

This project uses [mise](https://mise.jdx.dev/) to manage development tools
(ShellCheck, actionlint, uv, jq) and tasks. After
[installing mise](https://mise.jdx.dev/getting-started.html):

```bash
git clone https://github.com/akunzai/agent-skills.git
cd agent-skills

# Install the pinned tools declared in mise.toml
mise install

# Run all tests
mise run test

# Lint shell scripts and workflows
mise run lint
```

### Prerequisites

| Tool | Purpose |
| --- | --- |
| [mise](https://mise.jdx.dev/) | Provisions the tools below and runs tasks |
| Bash 3.2+ | Shipped and hook scripts must run on Bash 3.2 (stock macOS); the `bash32-compat` CI job enforces it |
| [ShellCheck](https://www.shellcheck.net/) | Shell linting (`mise run lint-shell`) |
| [actionlint](https://github.com/rhysd/actionlint) | GitHub Actions linting (`mise run lint-actions`) |
| [zizmor](https://github.com/zizmorcore/zizmor) | GitHub Actions security linting (`mise run lint-workflows`) |
| [gitleaks](https://github.com/gitleaks/gitleaks) | Secret scanning across git history (`mise run lint-secrets`) |
| [waza](https://github.com/microsoft/waza) | Skill spec + eval schema (`mise run lint-skills`) |
| [agentsview](https://github.com/kenn-io/agentsview) | CLI surface the `agentsview-*` skills cite (`mise run test-agentsview-contract`) |
| [SkillSpector](https://github.com/NVIDIA/SkillSpector) | Static security scan of every published skill and plugin (`mise run lint-skill-security`) |

To accept a new SkillSpector finding as a false positive or already-documented
behaviour, add an entry with a one-line reason to `.skillspector-baseline.yaml`
(a genuine issue gets fixed instead, not suppressed) and re-run
`mise run lint-skill-security` to confirm it is clear.

### Tool pin bumps

Dependabot cannot see the exact tool pins above (`mise.toml`'s `[tools]` and
`[tasks.*].tools`, plus `model-signing` in `scripts/sign-skills.sh`);
dependabot-core#12320 is on hold, and Dependabot only
covers this repo's GitHub Actions. `.github/workflows/bump-pinned-tools.yml`
runs weekly (and on `workflow_dispatch`) and does the same job by hand: for
each pin behind its latest stable release, it runs `scripts/bump-pinned-tools.sh`
to rewrite every file citing that version, runs the tool's own check (its
`mise run lint-*` / `test-*` task), and opens a `deps/<tool>-<version>` PR
with the release URL and that check's output.

A PR that workflow opens carries only the default `GITHUB_TOKEN`, and GitHub
does not run other workflows for a PR opened with it. The tool's own check
already ran in the bump job and its output is in the PR body; a maintainer
still closes and reopens the PR to trigger the full `tests.yml` suite before
merging.

## Writing a Skill

Each skill lives in `skills/<name>/` and must contain at least a `SKILL.md`.

```text
skills/<name>/
├── SKILL.md            # Required — main instructions
├── scripts/            # Optional — helper scripts the agent runs
├── references/         # Optional — docs the agent reads on demand
├── assets/             # Optional — templates and data files the agent copies or parses
├── agents/openai.yaml  # Manual-only skills only (see below)
└── skill.oms.sig       # Written by CI after merge; never edit or commit by hand
```

`references/` holds prose the agent reads; `assets/` holds files it copies
into a target or parses as data (document templates, lookup tables,
schemas), per the [Agent Skills spec](https://agentskills.io/specification#optional-directories).
Keep `SKILL.md` within its token budget (`.waza.yaml`, checked in CI by `waza tokens compare --strict`); move detail into `references/`.

### SKILL.md Requirements

The file must start with YAML frontmatter:

```yaml
---
name: my-skill
description: >-
  One-line description of when and how to use this skill.
license: MIT
metadata:
  capabilities: shell, network
---
```

Only these top-level keys are allowed, so a skill behaves the same on every
harness; `tests/skill-frontmatter.sh` enforces the list and `license: MIT`.

| Key | Required | Use |
| --- | --- | --- |
| `name`, `description` | Yes | Per the [Agent Skills spec](https://agentskills.io/specification#frontmatter) |
| `license` | Yes | `MIT`, the repository license; installers copy the skill without the root `LICENSE` |
| `metadata` | Yes | `capabilities` (below); `replaces` for a renamed skill |
| `compatibility` | No | Hard environment prerequisites only (runtime, system packages), up to 500 characters |
| `disable-model-invocation` | No | Manual-only skills (below) |
| `argument-hint` | No | Autocomplete hint for a skill invoked by name with arguments |

Other harness-specific keys (Claude Code's `when_to_use`, `model`, `effort`,
`context`, `hooks`, `paths`, `allowed-tools`, `disallowed-tools`, …) are
ignored elsewhere, so a skill that relied on them would trigger or act
differently per harness. Put trigger phrases in `description`.

`metadata.capabilities` is required: a comma-separated list of what the
skill can make the agent do, drawn from the vocabulary in
[SECURITY.md](SECURITY.md#capabilities), or `none` alone. Derive it from
the `SKILL.md`, references, and scripts, not the skill's name.
`tests/skill-capabilities.sh` enforces it. `allowed-tools` is not allowed:
it pre-approves tools rather than restricting them.

Write `SKILL.md` in **English**, including `description`. Agents follow
the file; English is the shared language across harnesses.

Also add `./skills/<name>` to the `skills` array in
`.claude-plugin/plugin.json` so `skills add` / `npx skills add` groups it under
**Charley Skills**, and list it in `README.md`; `tests/skill-catalog-sync.sh`
checks both.

### Manual-only skills

A skill with side effects, or one only the user should trigger by name
(never inferred from conversation), needs both (runtimes differ in which
one they honour; see `docs/agents/harnesses.md`):

- `disable-model-invocation: true` in `SKILL.md` frontmatter. Keep the
  `description` human-facing (a one-line summary) and drop trigger-phrase
  lists ("Use when the user says…"), since the model no longer auto-matches
  on it.
- `agents/openai.yaml` beside `SKILL.md`, with
  `policy.allow_implicit_invocation: false` and
  `interface.display_name`/`short_description`.

```yaml
# agents/openai.yaml
interface:
  display_name: "My Skill"
  short_description: "One-line summary"
policy:
  allow_implicit_invocation: false
```

### Adding Tests

Do not add grep-the-SKILL.md phrase locks. Skill structure is
`mise run lint-skills` (`waza check`); behavior is a Waza suite under
`evals/<name>/`. For helper scripts, add a test that actually runs the
script:

```bash
#!/usr/bin/env bash
set -euo pipefail

# ... invoke the script, assert exit codes and outputs
```

Register the test in `.github/workflows/tests.yml` under an appropriate job.

## Plugin versions

Installed plugins update only when the manifest `version` string changes;
which runtime keys updates on which manifest is in `docs/agents/harnesses.md`.
Each plugin under `plugins/<name>/` is an independently installed unit with
its own semver `version`: when shipped files under `plugins/<name>/` change,
bump `version` in `plugins/<name>/.claude-plugin/plugin.json`,
`plugins/<name>/.codex-plugin/plugin.json`, and the root
`plugins/<name>/plugin.json` (Antigravity) where it exists, and keep them equal.

- **Major**: existing users must reconfigure, reinstall, or adapt to broken
  hook, role-name, or permission-boundary contracts.
- **Minor**: new roles, hooks, runtime support, or backward-compatible
  contracts.
- **Patch**: text, script, or compatibility fixes.

`tests/plugin-version-bump.sh` enforces the bump. The repository-root
lifecycle manager copies Codex personal agents as a plugin post-action, so
run root `scripts/upgrade.sh` after a release.

Catalog skills under `skills/` are not plugins. Do not add them to
`.claude-plugin/marketplace.json` or `.agents/plugins/marketplace.json`.
Every marketplace plugin lives under `plugins/<name>/` and needs an entry in
both marketplace files. Root `.claude-plugin/plugin.json` is only the
`skills add` / `npx skills add` catalog (name kebab-cases to **Charley
Skills**); it has no `version` and is not installable as a plugin.

## Catalog releases

Catalog skills under `skills/` are independent skills that share one
repository version, a semver tag `vMAJOR.MINOR.PATCH`. Installers track the
branch by content hash, not by tag, so a release exists for readers: pushing
a tag that points at `main` runs `.github/workflows/release.yml`, which
publishes a GitHub Release with notes grouped by pull-request label.
`.github/workflows/pr-labeler.yml` derives the category label from the branch
prefix (`feat/`, `fix/`, `docs/`, `ci/`, `refactor/`, `test/`, `chore/`). PR
titles can use plain language; set `breaking` or `plugin-breaking` explicitly
when a change needs user attention or migration. Legacy Conventional Commit
`!` titles still infer the release label: a plugin scope (or `plugins`) gets
`plugin-breaking`, which has its own release-notes section. Titles without
that prefix preserve manually assigned release labels.

Because skills are installed and used independently rather than as one
coupled library, the `breaking` label surfaces user-facing migrations and
removals at the top of the release notes — it does **not** automatically
force a Major catalog tag:

- **Major**: reserved for major milestones decided by the maintainer, not
  tied to specific breaking-change criteria.
- **Minor**: a new skill, a new capability or trigger in an existing skill,
  or a single-skill removal, rename, trigger change (for example, making a
  skill manual-only), or storage migration.
- **Patch**: fixes, wording, tests, and evals.

Whenever a single skill is renamed, removed, or changes where or how it
stores data, still include the migration path for installed users even when
the release is a Minor: label the PR `breaking` and document the migration
steps in the PR description for the release notes (or in the skill's
`references/` when an agent runs the migration) rather than in `README.md`,
and declare the old name with `metadata.replaces` in a renamed skill's
frontmatter.

```bash
git tag v1.2.0 origin/main && git push origin v1.2.0
```

## Code Style

- All shell scripts must pass **ShellCheck** with no warnings.
- Use `#!/usr/bin/env bash` and `set -euo pipefail`.
- Indent with **2 spaces** (no tabs).
- Keep lines reasonable in length.

## Pull Request Process

1. Fork the repository and create a feature branch.
2. Make your changes with clear, focused commits.
3. Ensure `mise run test` and `mise run lint` pass.
4. Open a PR against `main`.
5. Describe what changed and link any related issues.
