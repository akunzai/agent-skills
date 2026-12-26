# Harness behaviour

What this repository's skills and plugins rely on under each runtime, one
section per harness. Plugin-specific consequences live in that plugin's
`AGENTS.md`; this file holds the runtime behaviour behind them.

## Claude Code

- **Update key**: marketplace plugins are pinned on the `version` string in
  that plugin's `.claude-plugin/plugin.json`.
  [`claude plugin update`](https://code.claude.com/docs/en/plugins-reference#version-management)
  skips when that string is unchanged, even if the git SHA moved. Root
  `.claude-plugin/plugin.json` is the `skills add` catalog, not a plugin.
- **Manual-only skills**: `disable-model-invocation: true` in `SKILL.md`
  frontmatter is honoured directly.
- **Plugin subagents** cannot nest, and do not support `hooks` or
  `permissionMode`. A `permissionMode` field on a plugin agent is ignored and
  logs `[WARN] ... sets permissionMode, which is ignored for plugin agents` to
  the debug log, once per file.

## Codex CLI

- **Marketplace**: plugins resolve only from `.agents/plugins/marketplace.json`,
  so every plugin needs an entry there.
- **Agents**: there is no plugin-bundled agent mechanism. Subagents are copies
  in a personal (`~/.codex/agents/`) or trusted-project (`.codex/agents/`)
  agents directory; the plugin `version` does not update them, so run root
  `scripts/upgrade.sh` after a release. Subagents may nest one hop.
- **Manual-only skills**: `disable-model-invocation` is not yet honoured
  ([openai/codex#29989](https://github.com/openai/codex/issues/29989)). Add
  `agents/openai.yaml` beside `SKILL.md` with
  `policy.allow_implicit_invocation: false`; its
  `interface.display_name`/`short_description` feed Codex's skill picker.
- **Dispatch gotchas**:
  - A prompt that both names an `agent_type` and asks the orchestrator to fully
    inherit conversation history is rejected by Codex's collaboration layer.
    Dispatch without full history inheritance (e.g. `fork_turns: none`).
  - The root session relays whatever the subagent's final message claims
    (counts, exit codes) without independently checking raw output. Ask
    explicitly for the subagent's raw output when the claim matters.
- **Filesystem sandbox (`secure-workspace`)**:
  When running under `sandbox_mode = "workspace-write"` with
  `default_permissions = "secure-workspace"`, macOS Seatbelt restricts write
  access strictly to the workspace root and `/tmp`. Plugin tools attempting to
  write to external state paths (such as `~/.local/state/<plugin>` or
  `~/.config/<plugin>`) fail with `Operation not permitted`. Allow external
  write targets in `~/.codex/config.toml` under
  `[permissions.secure-workspace.filesystem]`:
  ```toml
  "~/.local/state/spoken-tts" = "write"
  "~/.config/spoken-tts" = "write"
  ```

## GitHub Copilot CLI

Verified against Copilot CLI 1.0.82 on macOS.

### Manifests

Copilot's plugin loader accepts `.claude-plugin/marketplace.json` and
each plugin's `.claude-plugin/plugin.json` as-is, so no Copilot-specific
manifest exists in this repository. Copilot uses that plugin `version` as
its update key.

```bash
copilot plugin marketplace add akunzai/agent-skills   # or a local checkout path
copilot plugin install <plugin>@akunzai-agent-skills
```

GitHub's own docs describe `plugin.json` at the plugin root and
`marketplace.json` under `.github/plugin/`, with `.claude-plugin/` documented
only for the marketplace file. The plugin-manifest path is compatibility
behaviour rather than a documented contract — if a Copilot release stops
resolving `.claude-plugin/plugin.json`, add `.copilot-plugin/` rather than
moving the file.

### What Copilot picks up from a plugin

- `agents/*.md` — Claude-format subagent definitions load unchanged and are
  addressed by the same `<plugin>:<role>` name Claude Code uses. The
  `tools:` frontmatter maps onto Copilot's own tool names (`Read, Grep, Glob`
  resolves to `view, grep, glob`, with no `bash` and no edit tools), so a
  read-only role stays read-only.
- `hooks/hooks.json` — the Claude-shaped nested form
  (`hooks.<Event>[].hooks[].command`) registers, `${CLAUDE_PLUGIN_ROOT}` is
  substituted, and PascalCase `Stop` / `PostToolUse` are accepted alongside
  Copilot's own camelCase event names. A hook exiting 2 surfaces its stderr to
  the user and the session continues.
  On `Stop`, Copilot passes `transcript_path` (pointing to `events.jsonl`) rather
  than `last_assistant_message`. Assistant responses in `events.jsonl` are
  recorded under `{"type": "assistant.message", "data": {"content": "..."}}`.
- `skills/*/SKILL.md` — plugin skills load, as do personal skills from
  `~/.agents/skills/` and a project's `.claude/skills/`.

### Skills and slash commands

Copilot registers every loaded, user-invocable skill as a slash command
(`copilot skill list` shows what is loaded). It has no built-in wrap-up
command; `codexbar-quota-handoff` injects its wrap-up procedure through the
Stop / PostToolUse hook instead.

Copilot honours `disable-model-invocation: true` (fully since 1.0.74): the
model's `skill` tool call fails, so only the slash command loads the skill.
Waza's `inject_skill_body` therefore is the only way an eval reaches such a
skill, and it injects `SKILL.md` without its path, so the agent cannot resolve
the skill's relative `scripts/` links.

### Hook identity

`COPILOT_CLI=1` (with `COPILOT_PROJECT_DIR`) identifies a Copilot hook run.
Copilot also exports a bare `PLUGIN_ROOT` to plugin hooks and substitutes both
`${CLAUDE_PLUGIN_ROOT}` and `${PLUGIN_ROOT}`. `PLUGIN_ROOT` is therefore *not*
Codex-specific: any shared hook must test `COPILOT_CLI` before it, or Copilot
is misreported as Codex.

### Direct plugin installs and caching

Direct local installs (`copilot plugin install ./path`) perform a snapshot copy
into `~/.copilot/installed-plugins/_direct/<plugin>` rather than creating a
symlink. Local edits to `SKILL.md` or scripts are not visible in running or
subsequent sessions until re-installed with `copilot plugin install ./path`.

Furthermore, lightweight models (such as `MAI-Code-1.1-Flash`) strictly match
`$ARGUMENTS` descriptions in `SKILL.md`. If a subcommand (such as `test`) is
not listed in `$ARGUMENTS`, the model may omit invoking shell tools entirely and
return plain-text prose instead.

## Antigravity CLI (`agy`)

Verified on macOS, first against Antigravity CLI 1.2.7 and updated against 1.6.3; entries checked on another release name that version.

### Manifests & Installation

Antigravity CLI discovers and validates plugins via `plugin.json` located directly
at the plugin root (`plugins/<name>/plugin.json`).

Installation supports both local checkouts and remote GitHub repositories:

```bash
# Local directory
agy plugin install ./plugins/spoken-tts

# Remote GitHub repository (full repo or tree subpath)
agy plugin install https://github.com/akunzai/agent-skills/tree/main/plugins/spoken-tts
```

Remote installs clone the repository into `~/.gemini/config/plugins/<name>` and
record the import in `~/.gemini/config/import_manifest.json`.

`plugins/cheap-dev-workers` does not ship a root `plugin.json` for `agy`.
Verified with `agy plugin validate` on 1.6.3: Antigravity ignores any custom
`agents` path field in `plugin.json` and always loads `agents/*.md` expecting
`tools:` as a YAML `[]string` of Antigravity tool names (`read_file`,
`grep_search`, `run_command`), which conflicts with Claude Code / Copilot CLI's
`tools: Read, Grep, Glob` comma-separated string at the same path. Instead,
`scripts/setup.sh --plugin cheap-dev-workers --runtime antigravity` (and
`upgrade.sh` / `uninstall.sh`) syncs `antigravity-agents/*.md` into
`~/.gemini/config/agents/` with `subagent: true` and `mainAgent: false`.
Verified on Antigravity CLI 1.6.4: `grep_search` and `find_by_name` are not
exposed (even the built-in `research` subagent uses `read_file` and
`run_command`), so `antigravity-agents/repo-explorer.md` uses `read_file` and
`run_command` with prompt-enforced read-only boundaries.

### Lifecycle Hooks

- **Configuration path**: Root `hooks.json` in the plugin directory (`plugins/<name>/hooks.json`).
  Nested `hooks/hooks.json` is ignored by Antigravity CLI.
- **Schema**: Top-level keys are hook identifiers containing flat lists of handlers
  under event names (`PreInvocation`, `PostInvocation`, `PreToolUse`, `PostToolUse`, `Stop`).
- **Prompt Injection (`PreInvocation`)**: Unlike Claude Code's
  `UserPromptSubmit`, `PreInvocation` fires before *every* model invocation
  (including mid-turn tool loops, plan/execute handoffs, and background-task
  wakeups), not only on new user prompts. Alongside common fields
  (`conversationId`, `transcriptPath`, `lastUserInput`, `modelName`), the
  payload provides `invocationNum` (0-indexed within the turn) and
  `initialNumSteps`. Hooks that should run only on a new user message need to
  gate on `invocationNum == 0` and confirm that `USER_INPUT` follows the last
  `PLANNER_RESPONSE` in `transcriptPath` (verified on agy 1.5.25). Return
  `{ "injectSteps": [{ "systemMessage": { "systemMessage": "..." } }] }` to
  inject instructions; `ephemeralMessage` is deprecated and converted to a
  persistent hidden `systemMessage`. Hook stdout is parsed strictly as
  protojson, so emit `{}` on no-op exits rather than empty output.
- **Turn Completion (`Stop`)**: Receives `conversationId`, `transcriptPath`,
  and `continuationActive` (boolean; `true` while the agent is doing work
  requested by a `Stop` hook in the same turn, to prevent continuation loops) on
  stdin. Does not provide `last_assistant_message` directly; hooks parse the
  last `PLANNER_RESPONSE` step from the `transcript.jsonl` file. Return
  `{ "decision": "continue", "reason": "..." }` to keep the agent running, or
  `{}` to allow it to stop.
- **Identity**: `ANTIGRAVITY_AGENT=1` and `ANTIGRAVITY_CONVERSATION_ID` identify
  Antigravity runs. Hook payloads provide `conversationId` in camelCase.
  Antigravity also exports `PLUGIN_ROOT` and `PLUGIN_DATA` to plugin command
  hooks, so shared hooks must test `ANTIGRAVITY_AGENT` /
  `ANTIGRAVITY_CONVERSATION_ID` before `PLUGIN_ROOT` (otherwise Antigravity is
  misreported as Codex).
- **Model**: every hook payload carries `modelName`, the concrete model id
  of that invocation, even when the session is on `auto`
  (`gemini-4-neon-medium`, `claude-sonnet-5-5-low`). It follows a mid-session
  `/model` switch, and under Orchestrator it names whichever of the planner or
  the executor (which may be a Claude model) is invoked. Verified on agy 1.5.22.
