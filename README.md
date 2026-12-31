# Charley's Agent Skills

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![CI](https://github.com/akunzai/agent-skills/actions/workflows/tests.yml/badge.svg)](https://github.com/akunzai/agent-skills/actions/workflows/tests.yml)
[![Skill security](https://github.com/akunzai/agent-skills/actions/workflows/skill-security.yml/badge.svg)](https://github.com/akunzai/agent-skills/actions/workflows/skill-security.yml)

Reusable agent skills — compatible with Antigravity, Claude Code, Codex,
GitHub Copilot CLI, and more.
Those runtimes can load the skills; **effectiveness is measured only on
GitHub Copilot's agent runtime** via [Waza](https://github.com/microsoft/waza),
with models served through OpenRouter. See
[docs/evals/waza.md](docs/evals/waza.md).

## Why

AI agents are powerful out of the box, but they lack persistent memory
and opinionated workflows across sessions. This project fills that gap with
reusable skills grouped into three areas: **Engineering** (implementation
dispatch, git/forge workflows, toolchain, and tests), **Memory** (durable
project context that survives across sessions), and **Media** (website
walkthroughs as auto-zoom demo videos).

## Skills

### Install

Install and manage skills across agents with [Skills Manager](https://github.com/akunzai/skills-manager):

```bash
skills add akunzai/agent-skills
```

Alternatively, install via `npx skills`:

```bash
npx skills add akunzai/agent-skills
```

The interactive picker groups the catalog as **Charley Skills**.

### Engineering

#### [`setup-agent-ready-repo`](skills/setup-agent-ready-repo/SKILL.md)

Set up a repository so agents can file tickets, open pull or merge
requests, and verify their own changes. Interviews once, then writes
`docs/agents/issue-tracker.md`, a forge-specific pull/merge request
document, `docs/agents/verification.md`, and `AGENTS.md` lines that
say when to read them. Wraps whatever already starts the project into one
non-interactive command, runs it, and records what it could not verify
rather than claiming a pass.

#### [`tech-lead`](skills/tech-lead/SKILL.md)

Delegate implementation as a tech lead: split slices, brief an implementer
with the cheapest live model and matching installed implementation skills,
isolate independent slices in git worktrees, then accept the result in the
primary session. Review skills stay with the tech lead after the implementer
returns. Manual-only: invoke with `/tech-lead`.

#### [`mise`](skills/mise/SKILL.md)

One `mise.toml` as the version source: prefix runtimes, tasks over scripts,
host then CI then containers.

#### [`dotnet-upgrade`](skills/dotnet-upgrade/SKILL.md)

Upgrade a .NET codebase — .NET Framework 4.x to modern .NET, or an
out-of-support .NET to the current LTS — as a resumable, tier-by-tier plan
that lands work on trunk in small requests, gives each host a new entry
point beside the old one, and cuts hosts over one at a time.

#### [`backfill-unit-tests`](skills/backfill-unit-tests/SKILL.md)

Detect an existing codebase's test framework and backfill unit test
coverage for gaps, validating each generated test builds, is
CI-discoverable, and actually fails on broken code. For interactive
feature-first development, use `tdd` instead.

#### [`write-e2e-tests`](skills/write-e2e-tests/SKILL.md)

Turn a browser UI flow into a durable, checked-in Playwright Test e2e
spec. Unblocks a missing Playwright toolchain or
[cuawright-web](https://github.com/microsoft/CUAWright) run after
confirmation, converts Critical Points to assertions, and validates the
result is stable and CI-discoverable.

#### [`tidy-commits`](skills/tidy-commits/SKILL.md)

Clean up local git commit history before review or merge. Use it to turn WIP,
fixup, review-fix, format-only, poorly ordered, unsigned, or poorly messaged
commits into a clear, verified branch story.

#### [`pr-workflow`](skills/pr-workflow/SKILL.md)

Standard operating procedure for preparing, opening, and managing Pull Requests (PR) and Merge Requests (MR) safely with preflight checks, commit scoping, and issue auto-closing rules.

#### [`github-epic`](skills/github-epic/SKILL.md)

Manage multi-issue epics, parent-child task hierarchies, and blocking dependencies natively on GitHub (`gh api ... sub_issues` and `dependencies/blocked_by`).

#### [`gitlab-epic`](skills/gitlab-epic/SKILL.md)

Manage multi-issue epics and task hierarchies on GitLab (supporting Premium/Ultimate native epics and Free/CE tier label & markdown emulation).

### Memory

#### [`agents-md`](skills/agents-md/SKILL.md)

Audit, create, slim, and maintain `AGENTS.md` as a small index: one-sentence
project description, non-default package manager, non-standard commands, and
pointers. Spends the instruction budget on every-task facts; offloads the rest.

Use it when you want to:

- Bootstrap an `AGENTS.md` from repo evidence (not an init-script dump)
- Audit, score, and slim an existing `AGENTS.md` (contradictions, bloat, micromanagement)
- Prevent recurrence after solving a problem: distill actionable rules and
  place them where whoever would break them must pass (enforced in code,
  commented at the site, or in a referenced topic doc)

#### [`reflect`](skills/reflect/SKILL.md)

Reflect on a correction or a repeated mistake and turn the lesson into the
strongest enforcer that reaches the next agent: a check that goes red on the
mistake, a comment at the site, or, last, a doc line. When a written rule
already forbade the mistake, it finds why the rule failed (overridden, out of
reach, weakly worded, buried) instead of adding a second copy.

Use it when you want to:

- Reflect after you correct the agent (it also triggers on its own)
- Audit a repo's agent-facing text: delete what restates code, convert what is
  enforceable into checks, and keep only concise judgement calls

#### [`agents-memory`](skills/agents-memory/SKILL.md)

Explicitly record, recall, or forget something worth remembering — decides
scope (global vs. project) and tier (short-term candidate vs. long-term
durable) when recording.
Autonomous recurrence-prevention after a correction or a solved problem
belongs to `reflect`.

#### [`agentsview-extract`](skills/agentsview-extract/SKILL.md)

Mine recorded agent history for gotchas and preferences to hand to `reflect`, or for a repeated workflow to draft as a new skill. After confirmation, installs AgentsView, the official `agentsview-finding-history` skill, and `reflect` when they are missing.

#### [`agentsview-resume`](skills/agentsview-resume/SKILL.md)

Take over an unfinished session recorded by AgentsView — from another
agent, another project, or another machine. Delegates the transcript
read to a subagent, returns a bounded handoff, verifies it against the
current repository, then stops for your call.

### Media

#### [`record-walkthrough`](skills/record-walkthrough/SKILL.md)

Record a website walkthrough as a demo video with auto-zoom on clicks.
Playwright captures the viewport; a click log drives zoom clusters in the
rendered video.

## Plugins

Agent-runtime wrappers distributed through the `akunzai-agent-skills`
marketplace manifest.

### Install

`spoken-tts` and `reply-language-guard` can be installed directly with native
runtime commands on all four runtimes, and `cheap-dev-workers` can use native
commands on Claude Code and GitHub Copilot CLI. Use `scripts/setup.sh` for
`cheap-dev-workers` on Codex CLI and Antigravity CLI (personal-agent sync) and
for `codexbar-quota-handoff` on every runtime (CodexBar host integration).

<details>
<summary>Claude Code</summary>

```bash
claude plugin marketplace add akunzai/agent-skills
claude plugin install <plugin>@akunzai-agent-skills
```

Use for `spoken-tts`, `reply-language-guard`, and `cheap-dev-workers`.

</details>

<details>
<summary>Codex CLI</summary>

```bash
codex plugin marketplace add akunzai/agent-skills
codex plugin add <plugin>@akunzai-agent-skills
```

Use for `spoken-tts` and `reply-language-guard` (`cheap-dev-workers` and
`codexbar-quota-handoff` use `scripts/setup.sh`). Codex upgrades its
marketplace snapshot as a unit (`codex plugin marketplace upgrade
akunzai-agent-skills`) because its CLI does not expose a per-plugin update
command.

</details>

<details>
<summary>Antigravity CLI (<code>agy</code>)</summary>

```bash
agy plugin install https://github.com/akunzai/agent-skills/tree/main/plugins/<plugin>
```

Use for `spoken-tts` and `reply-language-guard` (`cheap-dev-workers` and
`codexbar-quota-handoff` use `scripts/setup.sh`).

</details>

<details>
<summary>GitHub Copilot CLI</summary>

```bash
copilot plugin marketplace add akunzai/agent-skills
copilot plugin install <plugin>@akunzai-agent-skills
```

Use for `spoken-tts`, `reply-language-guard`, and `cheap-dev-workers`.

</details>

<details>
<summary>Extra setup, upgrading, and uninstalling (<code>scripts/setup.sh</code>)</summary>

The plugins that need extra setup — host integration for
`codexbar-quota-handoff`, personal-agent sync for `cheap-dev-workers` on Codex
CLI and Antigravity CLI — must be installed from a clone of this repository:

```bash
bash scripts/setup.sh --plugin codexbar-quota-handoff
bash scripts/setup.sh --plugin cheap-dev-workers
```

To manage every detected runtime at once, or to upgrade and uninstall, use
the lifecycle scripts. They read the marketplace catalog, show each
plugin's installed state, and only apply relevant selections:

```bash
bash scripts/setup.sh
bash scripts/upgrade.sh
bash scripts/uninstall.sh
```

Use `--help` for non-interactive runtime/plugin filters suitable for scripts
and CI. These repository-root scripts are the only public plugin lifecycle
entry points; plugin-local scripts are internal post-actions.

On Windows, run them with Git Bash (`"C:\Program Files\Git\bin\bash.exe"
scripts/setup.sh …`), not the `bash.exe` in `WindowsApps`, which is WSL and
cannot see your Windows `claude` / `codex`.

</details>

### Available plugins

- [`codexbar-quota-handoff`](plugins/codexbar-quota-handoff/README.md) — a
  plugin for every plugin runtime that reminds the
  agent to wrap up when
  [CodexBar](https://github.com/steipete/CodexBar) detects that tool's
  own quota is nearly exhausted, and to ask before writing a handoff
  document if the session has unfinished work a later session cannot
  reconstruct. Machine-specific (depends on your own CodexBar installation
  and account authorization) rather than something a visitor installs
  directly.
- [`cheap-dev-workers`](plugins/cheap-dev-workers/README.md) — narrow cheap-model
  workers for repository evidence, running-app evidence capture, and safe-log
  summaries across every plugin runtime.
- [`reply-language-guard`](plugins/reply-language-guard/README.md) — nudges
  the agent back to your reply language (configured, or the Chinese,
  Japanese, or Korean you type) when its replies drift into another language
  during long, tool-heavy turns.
- [`spoken-tts`](plugins/spoken-tts/README.md) — opt-in per-conversation spoken
  summaries (`<spoken>` tags) and a CLI to speak a named passage, using
  `edge-tts` (recommended) or macOS `say`.

## Security

Skills here run with your agent's permissions, so each one declares what it
can do before you install it: `metadata.capabilities` in its `SKILL.md`
(network, installs tools, edits agent instructions, …). CI scans every change
with SkillSpector, gitleaks, zizmor and a hidden-Unicode check; GitHub Actions
are pinned by SHA, and tool pins get weekly bump pull requests.

See [SECURITY.md](SECURITY.md) for the threat model, the capability
vocabulary, how each [OWASP Agentic Skills Top 10](https://owasp.github.io/www-project-agentic-skills-top-10/)
risk is handled here, and how to report a vulnerability.

## Contributing

Contributions are welcome! Please see [CONTRIBUTING.md](CONTRIBUTING.md) for
guidelines on how to get started.
