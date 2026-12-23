#!/usr/bin/env bash
# reply-language-guard hook: when the agent's user-facing text drifts out of
# the user's reply language, tell the agent once and let it carry on. The
# reply language is the configured one (REPLY_LANGUAGE_GUARD_LANGUAGE, else
# Claude Code's `language` setting), or else the Chinese, Japanese, or Korean
# the user types. A one-off reply-language setting fades over long,
# tool-heavy turns; this hook only speaks up after the drift has happened.
#
# Usage (from the plugin hook manifests):
#   guard.sh turn   PostToolUse (Claude Code, Codex, Copilot) or PreInvocation
#                   (Antigravity): judge the text written since the last check.
#   guard.sh final  Stop: judge the final reply; ask for a rewrite once.
#
# Fails open: no jq, no transcript, an unknown transcript format, or any parse
# error leaves the turn alone. Antigravity always gets a JSON object on stdout.
set -euo pipefail

mode="${1:-turn}"
# Parameter expansion, not dirname: nothing outside bash may be needed before
# the jq check below, or a stripped PATH would fail closed.
script_dir="${BASH_SOURCE[0]%/*}"
[[ "$script_dir" != "${BASH_SOURCE[0]}" ]] || script_dir="."

# Antigravity needs a JSON object on stdout even when nothing is injected.
is_antigravity=0
if [[ -n "${ANTIGRAVITY_AGENT:-}" || -n "${ANTIGRAVITY_CONVERSATION_ID:-}" ]]; then
  is_antigravity=1
fi

pass() {
  [[ "$is_antigravity" == 1 ]] && printf '{}\n'
  exit 0
}

# Grok Build loads Claude Code plugin hooks but is not a supported runtime.
[[ -z "${GROK_HOOK_EVENT:-}" ]] || exit 0
[[ "$mode" == turn || "$mode" == final ]] || pass
command -v jq >/dev/null 2>&1 || pass

input="$(cat)"
field() {
  # jq on Windows can emit CRLF; strip it so values compare cleanly.
  printf '%s' "$input" | jq -r "$1 // empty" 2>/dev/null | tr -d '\r' || true
}

# Host detection follows docs/agents/harnesses.md: check Copilot before the
# bare PLUGIN_ROOT that Codex sets, because Copilot exports it too.
if [[ "$is_antigravity" == 1 || -n "$(field '.conversationId')" ]]; then
  is_antigravity=1
  fmt="antigravity"
elif [[ -n "${COPILOT_CLI:-}" ]]; then
  fmt="copilot"
elif [[ -n "${PLUGIN_ROOT:-}" ]]; then
  fmt="codex"
else
  fmt="claude"
fi

# A subagent's text is not shown to the user.
[[ -z "$(field '.agent_id')" ]] || pass
# Stop already blocked once for this reply: never loop.
[[ "$(field '.stop_hook_active')" != "true" && "$(field '.continuationActive')" != "true" ]] || pass

transcript="$(field '.transcript_path // .transcriptPath')"
session="$(field '.session_id // .conversationId // .sessionId')"
[[ -n "$transcript" && -f "$transcript" && -n "$session" ]] || pass

state_dir="${REPLY_LANGUAGE_GUARD_STATE_DIR:-/tmp/reply-language-guard-${UID:-$(id -u)}}"
# /tmp is shared and the name is predictable: use the directory only if it is
# ours, private, and not a symlink someone planted. (Codex's workspace-write
# sandbox allows /tmp but not the usual per-user state paths.) A directory the
# user named keeps its own permissions.
mkdir -m 700 "$state_dir" 2>/dev/null || true
[[ -d "$state_dir" && ! -L "$state_dir" && -O "$state_dir" ]] || pass
if [[ -z "${REPLY_LANGUAGE_GUARD_STATE_DIR:-}" ]]; then
  chmod 700 "$state_dir" 2>/dev/null || pass
fi
state_file="$state_dir/$(printf '%s' "$session" | tr -cd 'A-Za-z0-9._-').state"

# Parallel tool calls fire this hook at once: serialise them per session, or
# each reads the same state and every one of them reminds. The lock is a file
# bash creates under noclobber, which opens it with O_EXCL, so the kernel
# decides the race. Not `mkdir`: uutils coreutils 0.10.0, Ubuntu 26.04's
# default, reports success when the directory already exists
# (https://github.com/uutils/coreutils/pull/13986). A lock left by a killed
# run expires; a directory lock from an older version is cleared the same way.
lock="$state_file.lock"
locked=0
for _ in 1 2 3 4 5 6 7 8 9 10; do
  if (set -o noclobber; : > "$lock") 2>/dev/null; then
    locked=1
    break
  fi
  if [[ -n "$(find "$lock" -maxdepth 0 -mmin +1 2>/dev/null)" ]]; then
    rm -f "$lock" 2>/dev/null || rmdir "$lock" 2>/dev/null || true
    continue
  fi
  sleep 0.2
done
[[ "$locked" == 1 ]] || pass
trap 'rm -f "$lock" 2>/dev/null || true' EXIT

last_id="" calls=0 reminded_at="" user_lang="" final_id=""
if [[ -f "$state_file" ]]; then
  while IFS='=' read -r key value; do
    case "$key" in
      last_id) last_id="$value" ;;
      calls) [[ "$value" =~ ^[0-9]+$ ]] && calls="$value" ;;
      reminded_at) [[ "$value" =~ ^[0-9]+$ ]] && reminded_at="$value" ;;
      user_lang) [[ "$value" =~ ^(zh|ja|ko)?$ ]] && user_lang="$value" ;;
      final_id) final_id="$value" ;;
    esac
  done < <(tr -d '\r' < "$state_file")
fi

# Thresholds come from past Claude Code sessions in a Chinese-speaking
# workflow: user-facing text sat below 0.1 or above 0.6 CJK share, almost
# never between, and texts under ~40 CJK chars plus Latin words were too
# short to judge reliably.
min_units="${REPLY_LANGUAGE_GUARD_MIN_UNITS:-40}"
threshold="${REPLY_LANGUAGE_GUARD_THRESHOLD:-0.3}"
cooldown="${REPLY_LANGUAGE_GUARD_COOLDOWN:-5}"
judge_mode="turn"

# The configured reply language, mapped to zh|ja|ko|en; "" when none is set
# or it names another language, and the user's typing then decides.
map_lang() {
  local l
  l="$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')"
  case "$l" in
    zh* | *chinese* | *中文* | *華語* | *华语* | *漢語* | *汉语*) printf 'zh' ;;
    ja* | *japanese* | *日本語* | *日文*) printf 'ja' ;;
    ko* | *korean* | *한국어* | *韓文*) printf 'ko' ;;
    en* | *english* | *英文*) printf 'en' ;;
  esac
}
configured="${REPLY_LANGUAGE_GUARD_LANGUAGE:-}"
if [[ -z "$configured" && "$fmt" == claude ]]; then
  # Claude Code settings, most specific first. Managed settings are not read.
  cwd="$(field '.cwd')"
  for f in ${cwd:+"$cwd/.claude/settings.local.json" "$cwd/.claude/settings.json"} \
    "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/settings.json"; do
    [[ -f "$f" ]] || continue
    configured="$(jq -r '.language // empty | strings' "$f" 2>/dev/null | tr -d '\r' || true)"
    [[ -z "$configured" ]] || break
  done
fi
target="$(map_lang "$configured")"
[[ "$mode" == final ]] && judge_mode="final"

# Only the transcript's tail is read: a long session's file runs to tens of
# megabytes and this runs after every tool call.
# Lines are parsed one by one, so a half-written last line costs only itself.
verdict="$(tail -n "${REPLY_LANGUAGE_GUARD_WINDOW:-3000}" "$transcript" 2>/dev/null \
  | jq -cR 'fromjson? // empty' 2>/dev/null \
  | jq -sc \
      --arg fmt "$fmt" --arg after "$last_id" --arg target "$target" --arg cached "$user_lang" \
      --arg mode "$judge_mode" --argjson min "$min_units" --argjson thr "$threshold" \
      -f "$script_dir/extract.jq" 2>/dev/null | tr -d '\r' || true)"
[[ -n "$verdict" ]] || pass

read_verdict() { printf '%s' "$verdict" | jq -r "$1" | tr -d '\r'; }
v_user="$(read_verdict 'if .user_lang == null then "-" else .user_lang end')"
v_text="$(read_verdict '.text_lang // empty')"
v_judged="$(read_verdict '.judged')"
v_drift="$(read_verdict '.drift')"
v_last="$(read_verdict '.last_id // empty')"

# "-" means no typed message in the window: keep the cached language.
[[ "$v_user" == "-" ]] || user_lang="$v_user"
calls=$((calls + 1))
remind=0
if [[ "$v_judged" == true ]]; then
  [[ -n "$v_last" ]] && last_id="$v_last"
  if [[ "$v_drift" == true ]]; then
    if [[ "$mode" == final ]]; then
      # Ask once per reply even if a host omits stop_hook_active.
      if [[ -z "$v_last" || "$v_last" != "$final_id" ]]; then
        remind=1
        final_id="$v_last"
      fi
    elif [[ -z "$reminded_at" || $((calls - reminded_at)) -ge "$cooldown" ]]; then
      remind=1
      reminded_at="$calls"
    fi
  fi
fi

# Write a fresh file and rename it over the old one, so a symlink at the
# state path is replaced rather than followed.
tmp_state="$state_file.$$"
if printf 'last_id=%s\ncalls=%s\nreminded_at=%s\nuser_lang=%s\nfinal_id=%s\n' \
  "$last_id" "$calls" "$reminded_at" "$user_lang" "$final_id" > "$tmp_state" 2>/dev/null; then
  mv -f "$tmp_state" "$state_file" 2>/dev/null || rm -f "$tmp_state"
fi

[[ "$remind" == 1 ]] || pass

lang_name() {
  case "$1" in
    zh) printf 'Chinese' ;;
    ja) printf 'Japanese' ;;
    ko) printf 'Korean' ;;
    *) printf 'English' ;;
  esac
}
wrote="$(lang_name "$v_text")"
if [[ -n "$target" ]]; then
  expected="the user's reply language is set to $(lang_name "$target")"
else
  expected="the user writes in $(lang_name "$user_lang")"
fi
if [[ "$mode" == final ]]; then
  message="reply-language-guard: your final reply is in ${wrote}, but ${expected}. Rewrite that reply in the user's language as your instructions set it; code, identifiers, commands, and quoted output stay as they are."
else
  message="reply-language-guard: your recent messages to the user are in ${wrote}, but ${expected}. Write every user-facing message from here on, including notes between tool calls, in the user's language as your instructions set it; code, identifiers, commands, and quoted output stay as they are."
fi

if [[ "$is_antigravity" == 1 ]]; then
  if [[ "$mode" == final ]]; then
    jq -n --arg msg "$message" '{decision: "continue", reason: $msg}'
  else
    jq -n --arg msg "$message" '{injectSteps: [{systemMessage: {systemMessage: $msg}}]}'
  fi
  exit 0
fi
# Exit 2 hands stderr to the model in Claude Code, Codex, and Copilot.
printf '%s\n' "$message" >&2
exit 2
