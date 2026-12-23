# reply-language-guard Development

## Checks

From the repository root:

```bash
for test in tests/reply-language-guard-*.sh; do bash "$test"; done
mise run lint
```

## Layout

- `scripts/guard.sh` is the only hook entry point. `turn` judges text since
  the last check, and `final` judges the final reply. It detects the host
  from environment variables in the order `docs/agents/harnesses.md` gives,
  so `hooks/hooks.json` stays identical across Claude Code, Codex, and
  Copilot.
- `scripts/extract.jq` normalises each runtime's transcript format to typed
  user messages and agent text, and makes the decision. Add a runtime by
  adding a branch to `events`. In Claude Code transcripts, agent text includes
  non-empty `thinking` blocks: newer models return the notes between tool
  calls there, and hidden reasoning leaves those blocks empty.
- `hooks/hooks.json` uses the Claude Code, Codex, and Copilot format
  (`PostToolUse`, `PostToolUseFailure`, `Stop`; exit 2 hands stderr to the
  model). Claude Code and Copilot fire `PostToolUseFailure`, not
  `PostToolUse`, after a failed tool call
  (https://code.claude.com/docs/en/hooks#posttoolusefailure). Codex has no
  such event and ignores the key: its `HookEventsToml` does not deny unknown
  fields (codex-rs/protocol/src/hooks.rs, 0.178.0), and its `PostToolUse`
  already runs after a Bash command that exits non-zero. The root
  `hooks.json` is Antigravity's (`PreInvocation` running `turn` with
  `systemMessage`, and `Stop` running `final` with `continuationActive` and
  `decision: "continue"`; always a JSON object on stdout).

## Constraints

- Fail open. A missing `jq`, an unreadable transcript, or a format the jq
  program does not recognise must leave the turn alone, never block it.
- Never loop. `Stop` honours `stop_hook_active`, and mid-turn reminders wait
  out the cooldown.
- A typed user message is one that does not start with a tag or a generated
  heading. Injected notifications, system reminders, and expanded slash
  commands all do, and must not decide the user's language.
- A configured reply language outranks the typed one, because users who
  sometimes type English still want replies in their configured language.
  Tests set `CLAUDE_CONFIG_DIR` to a temporary directory so the developer's
  own settings never leak into a run.
- Default thresholds came from the CJK share of past Claude Code replies to
  Chinese prompts, which sat below 0.1 or above 0.6 almost without exception;
  none of about two thousand Chinese replies carried enough kana or Hangul to
  read as Japanese or Korean. Re-measure before moving them.
- Bash on Windows: use only `bash`, `jq`, and POSIX tools that Git Bash ships;
  strip `\r` from `jq` output, which can be CRLF there.
