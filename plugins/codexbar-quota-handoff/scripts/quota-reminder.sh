#!/usr/bin/env bash
# Quota-reminder hook shared by every consuming tool (Antigravity CLI,
# Claude Code, Codex CLI, GitHub Copilot CLI), registered on PreInvocation
# (Antigravity) and Stop / PostToolUse (others) through each tool's native hook
# location. A no-op unless codexbar-quota-flag.sh has written a flag, for this
# tool's provider, since the last time this fired.
#
# Antigravity CLI receives context via PreInvocation and returns an injected
# systemMessage on stdout with exit 0.
#
# For other tools, Stop alone fires only once per turn — after the whole nested
# tool-call loop finishes — so a long, continuous stretch of tool calls within a
# single turn (a real risk during an implementation-heavy session) could burn
# through the quota well before Stop ever gets a chance to fire. PostToolUse
# fires after every individual tool call instead, closing that gap; it can't
# block the way Stop can (the tool has already run by the time it fires), but
# exit 2 still surfaces its stderr to the model the same way, which is all this
# reminder ever needed.
#
# Which tool is running is inferred from environment variables each hook
# runner sets natively — not the shared CLAUDE_PLUGIN_ROOT compatibility
# alias, which all of these tools set and can't disambiguate anything:
#   - Antigravity sets ANTIGRAVITY_AGENT=1 or ANTIGRAVITY_CONVERSATION_ID.
#   - GitHub Copilot CLI sets COPILOT_CLI=1 (observed by dumping the hook
#     environment under Copilot CLI 1.0.82; COPILOT_PROJECT_DIR comes with
#     it). This must be checked *before* PLUGIN_ROOT: Copilot supports both
#     the ${CLAUDE_PLUGIN_ROOT} and ${PLUGIN_ROOT} placeholders and exports a
#     bare PLUGIN_ROOT to plugin hooks too, so the Codex test alone would
#     misreport Copilot as Codex and claim the Codex flag.
#   - Codex CLI sets a bare PLUGIN_ROOT *in addition to* the CLAUDE_PLUGIN_ROOT
#     alias, documented as "a Codex-specific extension that points to the
#     installed plugin root" (OpenAI's official Codex hooks reference,
#     learn.chatgpt.com/docs/hooks.md).
#   - None of these is set under Claude Code itself, which is the fallback.
#   - Grok Build loads Claude Code plugin hooks by default, so this script runs
#     there too and would claim the Claude flag. Its hook runner sets
#     GROK_HOOK_EVENT (observed under Grok Build 1.0.97; GROK_SESSION_ID also
#     leaks into tool shells, so it is not used). Grok is not a CodexBar
#     provider here: exit without touching any flag.
# This keeps hooks/hooks.json identical across tools — no per-tool
# arguments, and no risk of a tool's own shell reinterpreting a reminder
# argument (a path, or a leftover command string like "$handoff").
#
# When a flag is present, Antigravity injects a systemMessage step via
# stdout and exits 0. Other hosts exit 2 with a wrap-up procedure on stderr so
# the model surfaces the quota, asks before writing a handoff document if
# the session has unfinished work a later session cannot reconstruct, then
# deletes the flag so the same crossing doesn't surface again on the next
# tool call or turn. It fires again only after CodexBar detects a fresh
# threshold crossing for this provider and writes a new flag.
set -euo pipefail

if [[ -n "${GROK_HOOK_EVENT:-}" ]]; then
  exit 0
fi

if [[ -n "${ANTIGRAVITY_AGENT:-}" || -n "${ANTIGRAVITY_CONVERSATION_ID:-}" ]]; then
  provider="antigravity"
elif [[ -n "${COPILOT_CLI:-}" ]]; then
  provider="copilot"
elif [[ -n "${PLUGIN_ROOT:-}" ]]; then
  provider="codex"
else
  provider="claude"
fi

pass() {
  [[ "$provider" == "antigravity" ]] && printf '{}\n'
  exit 0
}

state_home="${XDG_STATE_HOME:-$HOME/.local/state}"
[[ "$state_home" == /* ]] || state_home="$HOME/.local/state"
flag_path="${CODEXBAR_QUOTA_FLAG_PATH:-$state_home/codexbar-quota-handoff/quota-low-${provider}.json}"

if [[ ! -f "$flag_path" ]]; then
  pass
fi

# Confirm jq is available *before* claiming the flag. Under `set -e`, a
# missing jq on the hook's own PATH would otherwise crash mid-parse (exit
# 127) after the flag was already renamed away by the `mv` below, silently
# losing the reminder for good -- a fresh crossing is the only thing that
# writes a new flag. Exit 1 (not 2): there is no parsed payload to relay,
# so surfacing a "wrap up" procedure to the model would be wrong; this is a
# local environment problem for a human to fix (install jq or extend
# PATH), so it goes to the user via stderr the way Claude Code's hook
# protocol treats exit 1, not to the model the way exit 2 does.
if ! command -v jq >/dev/null 2>&1; then
  printf 'codexbar-quota-handoff: jq not found on PATH; leaving quota flag in place\n' >&2
  exit 1
fi

# One machine can run an agent under several accounts: claude-swap's
# `cswap switch` rewrites Claude Code's default profile and `cswap run`
# isolates a session with CLAUDE_CONFIG_DIR; Codex isolates one with
# CODEX_HOME. CodexBar only polls the default profile's account, so a session
# logged in as a different account must leave the flag for the session it
# belongs to rather than claim it. The flag's account is the payload's
# `account`, or, when Hide personal info omits it, the default profile's
# account read here. Codex's email comes from its ID token claims, read the
# way CodexBar does. Either side unknown (API-key auth, or an unreadable
# credential) fails open to the single-account path.
account_email() {
  case "$provider" in
    claude)
      jq -r '.oauthAccount.emailAddress // empty' "$1/.claude.json" 2>/dev/null
      ;;
    codex)
      jq -r '
        .tokens.id_token | split(".")[1] | gsub("-"; "+") | gsub("_"; "/") | . as $s
        | . + ("===" | .[0:((4 - ($s | length) % 4) % 4)]) | @base64d | fromjson
        | .email // .["https://api.openai.com/profile"].email // empty
      ' "$1/auth.json" 2>/dev/null
      ;;
  esac
}
case "$provider" in
  claude) default_home="$HOME" session_home="${CLAUDE_CONFIG_DIR:-$HOME}" ;;
  codex) default_home="$HOME/.codex" session_home="${CODEX_HOME:-$HOME/.codex}" ;;
  *) default_home="" session_home="" ;;
esac
if [[ -n "$session_home" ]]; then
  session_account="$(account_email "$session_home")" || session_account=""
  flag_account="$(jq -r '.account // empty' "$flag_path" 2>/dev/null)" || flag_account=""
  if [[ -z "$flag_account" ]]; then
    flag_account="$(account_email "$default_home")" || flag_account=""
  fi
  if [[ -n "$session_account" && -n "$flag_account" ]] \
    && [[ "$(printf '%s' "$flag_account" | tr '[:upper:]' '[:lower:]')" \
      != "$(printf '%s' "$session_account" | tr '[:upper:]' '[:lower:]')" ]]; then
    exit 0
  fi
fi

# Antigravity has two quota pools (Gemini models; Claude and GPT), but
# CodexBar's quota_low lane for it is the higher of the two per window and
# its payload only names the window ("Session" / "Weekly"). So before claiming,
# check the pool the session's model draws from: when that pool is below the
# rule's threshold, the crossing belongs to the other pool, and the flag stays
# for a session that uses it. Anything unknown (model, window, CodexBar CLI
# output, threshold) fails open to reminding, as before.
antigravity_pool_below_threshold() {
  local model pool suffix usage threshold config candidate
  model="$(printf '%s' "$hook_input" | jq -r '.modelName // empty' 2>/dev/null)" || return 1
  case "$model" in
    gemini-*) pool="gemini" ;;
    claude-* | gpt-*) pool="3p" ;;
    *) return 1 ;;
  esac
  case "$(jq -r '.window // empty' "$flag_path" 2>/dev/null | tr '[:upper:]' '[:lower:]')" in
    session) suffix="5h" ;;
    weekly) suffix="weekly" ;;
    *) return 1 ;;
  esac
  command -v codexbar >/dev/null 2>&1 || return 1
  usage="$(codexbar usage --provider antigravity --json 2>/dev/null \
    | jq -r --arg id "antigravity-quota-summary-${pool}-${suffix}" \
      'first(.[].usage.extraRateWindows[]? | select(.id == $id) | .window.usedPercent) // empty' \
      2>/dev/null)" || return 1
  [[ -n "$usage" ]] || return 1
  config="${CODEXBAR_CONFIG:-}"
  if [[ -z "$config" ]]; then
    for candidate in "${XDG_CONFIG_HOME:-$HOME/.config}/codexbar/config.json" "$HOME/.codexbar/config.json"; do
      if [[ -f "$candidate" ]]; then
        config="$candidate"
        break
      fi
    done
  fi
  threshold=""
  if [[ -n "$config" ]]; then
    threshold="$(jq -r 'first((.hooks.events // [])[] | select(.id == "agent-skills-codexbar-quota-handoff-antigravity") | .threshold) // empty' \
      "$config" 2>/dev/null)" || threshold=""
  fi
  # Without the rule's threshold, the crossing's own usage is an upper bound.
  [[ -n "$threshold" ]] || threshold="$(jq -r '.usagePercent // empty' "$flag_path" 2>/dev/null)" || return 1
  [[ -n "$threshold" ]] || return 1
  awk -v u="$usage" -v t="$threshold" 'BEGIN { exit !((u + 0) / 100 < (t + 0)) }'
}
if [[ "$provider" == "antigravity" ]]; then
  hook_input=""
  [[ -t 0 ]] || hook_input="$(cat)"
  if antigravity_pool_below_threshold; then
    pass
  fi
fi

# Claim the flag with an atomic rename rather than read-then-delete: Stop and
# PostToolUse are both registered on the same script, and PostToolUse fires
# once per tool call, so multiple tool calls finishing in the same parallel
# batch can spawn concurrent invocations of this script for the same
# crossing. A plain `cat` followed by `rm -f` is a TOCTOU race — two
# processes could both read the flag before either deletes it, printing the
# reminder twice. `mv` within one filesystem is atomic, so only one
# process's rename can succeed against a given source path; every other
# concurrent invocation's `mv` fails (source already gone) and it exits 0
# silently instead of duplicating the reminder. Trade-off: a crash between
# the claim and printing the reminder loses that reminder silently instead
# of retrying — acceptable for a non-critical, self-healing notification
# (a fresh crossing writes a new flag regardless), and far rarer than the
# duplicate-print risk this replaces.
claimed_path="${flag_path}.claimed.$$"
if ! mv "$flag_path" "$claimed_path" 2>/dev/null; then
  pass
fi

payload="$(cat "$claimed_path")"
rm -f "$claimed_path"

window="$(printf '%s' "$payload" | jq -r '.window // "unknown"')"
usage_percent="$(printf '%s' "$payload" | jq -r '.usagePercent // 0')"
reset_at="$(printf '%s' "$payload" | jq -r '.resetAt // "unknown"')"
pct_display="$(awk -v p="$usage_percent" 'BEGIN { printf "%.0f", (p + 0) * 100 }')"

# A flag can sit unclaimed for a while (e.g. no tool call or Stop fired
# between CodexBar writing it and this hook running next), so by the time we
# get here the reset the payload warned about may already be behind us —
# relaying it then would just confuse the user with a stale window. Try GNU
# `date -d` first, then BSD/macOS `date -j -f`; if neither can parse
# resetAt, fail open (still show the reminder) rather than silently drop a
# real crossing over a format we don't recognize.
if [[ "$reset_at" != "unknown" ]]; then
  reset_epoch="$(date -u -d "$reset_at" +%s 2>/dev/null)" \
    || reset_epoch="$(date -u -j -f '%Y-%m-%dT%H:%M:%SZ' "$reset_at" +%s 2>/dev/null)" \
    || reset_epoch=""
  if [[ -n "$reset_epoch" ]] && (( reset_epoch < $(date -u +%s) )); then
    pass
  fi
fi

# Destination for a handoff document, if the user later agrees to write one.
# Probe only the Skills Manager master copy (~/.agents/skills/agents-memory).
# Do not --ensure: the user has not agreed yet, so create no directories.
resolve_handoff_dest() {
  local today skill_md proj_script resolved
  today="$(date +%Y-%m-%d)"
  skill_md="${HOME}/.agents/skills/agents-memory/SKILL.md"
  proj_script="${HOME}/.agents/skills/agents-memory/scripts/proj-memory-path.sh"

  if [[ -f "$skill_md" ]]; then
    resolved=""
    if [[ -x "$proj_script" ]] \
      && env -u GIT_DIR -u GIT_WORK_TREE -u GIT_PREFIX \
        git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
      resolved="$("$proj_script" 2>/dev/null)" || resolved=""
      if [[ -n "$resolved" && "$resolved" == /* ]]; then
        printf '%s/%s-handoff-<topic>.md' "$resolved" "$today"
        return
      fi
    fi
    printf '%s/.agents/memories/%s-handoff-<topic>.md' "$HOME" "$today"
    return
  fi

  printf '%s/%s-quota-handoff.md (never a temp dir)' "$(pwd)" "$today"
}

dest_spec="$(resolve_handoff_dest)"

# Trailing sentinel keeps the final newline that command substitution would
# otherwise strip before we print or embed the message.
message="$(
  printf 'CodexBar detected your %s quota is at %s%% used (resets around %s). Tell the user. Once per crossing.\n' \
    "$window" "$pct_display" "$reset_at"
  printf 'Finish in-flight tools. Then, from this conversation only (no extra tools), before your next user-facing reply: if unfinished work a later session could not reconstruct from git/issues/PRs/docs, ask whether to write a handoff document (one-line summary; would go to %s); if none, do not ask or write. That reply is only the quota facts plus that question if any. Then stop.\n' \
    "$dest_spec"
  printf 'If they agree: create a new file at that path (replace <topic> if present; pick a non-colliding name; do not overwrite). Redact secrets; no transcript; reference artifacts; include goal, done, next, suggested skills if any, and this quota reset. Do not invoke agents-memory. Reply with the path. If they decline, do not write.\n'
  printf x
)"
message="${message%x}"

if [[ "$provider" == "antigravity" ]]; then
  jq -n --arg msg "$message" '{injectSteps: [{systemMessage: {systemMessage: $msg}}]}'
  exit 0
fi

printf '%s' "$message" >&2
exit 2
