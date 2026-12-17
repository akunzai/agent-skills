# reply-language-guard

Keeps the agent answering in your language during long, tool-heavy turns.

A reply-language setting is one instruction among a growing pile of English
tool output, notifications, commit messages, and code. Deep into a long
session, the agent's notes between tool calls slip into English, now and then
into another CJK language, and the final reply follows. This plugin watches
for that drift and tells the agent only after it has happened, so it costs no
context while replies stay in your language.

- **Which language**: your configured reply language, so replies stay in it
  even when you type in English: `REPLY_LANGUAGE_GUARD_LANGUAGE`, else Claude
  Code's `language` setting (project `.claude/settings.local.json`, then
  `.claude/settings.json`, then your user settings). Chinese, Japanese,
  Korean, and English are recognised, for example `zh-TW`, `日本語`, `ko`, or
  `English`. With none of these set, the Chinese, Japanese, or Korean of your
  last typed message decides (Hangul means Korean, kana means Japanese, other
  CJK text means Chinese), and typing in English turns it off for that turn.
- **During a turn**: after a tool call, failed ones included (Claude Code,
  Codex, Copilot), or before a model call (Antigravity CLI), it judges the
  text written since its last check. If that text is in another language, it adds a one-line reminder
  naming both languages, then stays quiet for at least five checks.
- **At the end of a turn** (Claude Code, Codex, Copilot): if the final reply
  is in another language, it asks once for a rewrite.
- **What counts**: code blocks, inline code, and URLs are ignored. Text is
  judged once it holds about 40 CJK characters plus English words; anything
  shorter waits for more. When the reply language is Chinese, Japanese, or
  Korean, a single message with no CJK characters and at least five English
  words counts as English on its own, so a short English note between tool
  calls is caught even right after a Chinese one. Text counts as English when CJK characters make up
  less than 30% of that total; otherwise Hangul as at least half of its CJK
  characters makes it Korean, kana as at least 15% of its kana and Han makes
  it Japanese, and the rest is Chinese.
- **Exceptions**: when your last typed message names the other language, as
  in 「請用英文回覆」 or "answer in English", text in it is left alone.
  Subagent text is never judged.

Its `PostToolUse`, `PostToolUseFailure`, `Stop`, and `PreInvocation` hooks
read the tail of the session transcript on this machine and keep a small
state file under `/tmp`; see [SECURITY.md](../../SECURITY.md#plugin-hooks).

## Install

Requires `bash` and `jq` (on Windows, Git Bash plus `jq` on `PATH`). Without
`jq` the hooks do nothing.

From the repository root (Antigravity CLI via `--runtime antigravity`,
Claude Code, Codex, and Copilot):

```bash
bash scripts/setup.sh --plugin reply-language-guard
```

Or enable `reply-language-guard` from this marketplace in Claude Code or
Copilot. Codex uses `.agents/plugins/marketplace.json`. Antigravity CLI:

```bash
agy plugin install https://github.com/akunzai/agent-skills/tree/main/plugins/reply-language-guard
```

## Tuning

Environment variables, read by the hook process:

| Variable | Default | Meaning |
| --- | --- | --- |
| `REPLY_LANGUAGE_GUARD_LANGUAGE` | unset | Reply language, over Claude Code's `language` setting |
| `REPLY_LANGUAGE_GUARD_THRESHOLD` | `0.3` | CJK share below which text counts as English |
| `REPLY_LANGUAGE_GUARD_MIN_UNITS` | `40` | CJK characters plus English words needed before judging |
| `REPLY_LANGUAGE_GUARD_COOLDOWN` | `5` | Checks to wait after a mid-turn reminder |
| `REPLY_LANGUAGE_GUARD_WINDOW` | `3000` | Transcript lines read from the end |
| `REPLY_LANGUAGE_GUARD_STATE_DIR` | `/tmp/reply-language-guard-$UID` | Per-session state |

## Limits

- It tells Chinese, Japanese, Korean, and Latin-script text apart, not
  Traditional from Simplified Chinese, nor English from other Latin-script
  languages. Which variant to write comes from your own language setting or
  instructions.
- Claude Code's managed settings are not read; set
  `REPLY_LANGUAGE_GUARD_LANGUAGE` if your language comes only from there.
  Other runtimes have no such setting, so they need the variable or follow
  your typing.
- Antigravity CLI has no blocking end-of-turn check, so a final reply that
  drifts with no drift earlier in the turn is not caught there.
