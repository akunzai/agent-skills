#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
NAME="reply-language-guard"
PLUGIN_DIR="$ROOT_DIR/plugins/$NAME"
CLAUDE_PLUGIN_JSON="$PLUGIN_DIR/.claude-plugin/plugin.json"
CODEX_PLUGIN_JSON="$PLUGIN_DIR/.codex-plugin/plugin.json"
ANTIGRAVITY_PLUGIN_JSON="$PLUGIN_DIR/plugin.json"
ANTIGRAVITY_HOOKS_JSON="$PLUGIN_DIR/hooks.json"
HOOKS_JSON="$PLUGIN_DIR/hooks/hooks.json"
CLAUDE_MARKETPLACE_JSON="$ROOT_DIR/.claude-plugin/marketplace.json"
CODEX_MARKETPLACE_JSON="$ROOT_DIR/.agents/plugins/marketplace.json"

fail() {
  echo "$NAME manifest check failed: $*" >&2
  exit 1
}

for f in "$CLAUDE_PLUGIN_JSON" "$CODEX_PLUGIN_JSON" "$ANTIGRAVITY_PLUGIN_JSON" \
  "$ANTIGRAVITY_HOOKS_JSON" "$HOOKS_JSON" \
  "$CLAUDE_MARKETPLACE_JSON" "$CODEX_MARKETPLACE_JSON"; do
  [ -f "$f" ] || fail "$f is missing"
  jq empty "$f" 2>/dev/null || fail "$f is not valid JSON"
done

for f in "$CLAUDE_PLUGIN_JSON" "$CODEX_PLUGIN_JSON" "$ANTIGRAVITY_PLUGIN_JSON"; do
  [ "$(jq -r '.name' "$f")" = "$NAME" ] || fail "$f does not name $NAME"
done

CLAUDE_VER="$(jq -r '.version' "$CLAUDE_PLUGIN_JSON")"
[ "$(jq -r '.version' "$CODEX_PLUGIN_JSON")" = "$CLAUDE_VER" ] || fail "Codex version differs from Claude"
[ "$(jq -r '.version' "$ANTIGRAVITY_PLUGIN_JSON")" = "$CLAUDE_VER" ] || fail "Antigravity version differs from Claude"

[ "$(jq -r '.hooks' "$CODEX_PLUGIN_JSON")" = "./hooks/hooks.json" ] \
  || fail "Codex hooks field must point at ./hooks/hooks.json"

# Claude Code, Codex, and Copilot share the nested hooks file. A failed tool
# call fires PostToolUseFailure, not PostToolUse, in Claude Code and Copilot.
# shellcheck disable=SC2016
for pair in "PostToolUse:turn" "PostToolUseFailure:turn" "Stop:final"; do
  event="${pair%%:*}" mode="${pair#*:}"
  command="$(jq -r ".hooks.${event}[0].hooks[0].command // empty" "$HOOKS_JSON")"
  [ "$command" = '${CLAUDE_PLUGIN_ROOT}/scripts/guard.sh '"$mode" ] \
    || fail "hooks.json $event must run guard.sh $mode under \${CLAUDE_PLUGIN_ROOT} (got: $command)"
done
for event in UserPromptSubmit SubagentStop PreToolUse; do
  if jq -e ".hooks.${event}" "$HOOKS_JSON" >/dev/null; then
    fail "hooks.json must not register $event"
  fi
done

# Antigravity reads only the root hooks file.
# shellcheck disable=SC2016
for pair in "PreInvocation:turn" "Stop:final"; do
  event="${pair%%:*}" mode="${pair#*:}"
  command="$(jq -r ".\"$NAME\".${event}[0].command // empty" "$ANTIGRAVITY_HOOKS_JSON")"
  [ "$command" = '${CLAUDE_PLUGIN_ROOT:-.}/scripts/guard.sh '"$mode" ] \
    || fail "Antigravity $event must run guard.sh $mode (got: $command)"
done

[ -x "$PLUGIN_DIR/scripts/guard.sh" ] || fail "guard.sh is not executable"
[ -f "$PLUGIN_DIR/scripts/extract.jq" ] || fail "extract.jq is missing"

jq -e --arg n "$NAME" '.plugins[] | select(.name == $n and .source == "./plugins/\($n)")' \
  "$CLAUDE_MARKETPLACE_JSON" >/dev/null || fail "Claude marketplace entry is missing"
jq -e --arg n "$NAME" '.plugins[] | select(.name == $n and .source.path == "./plugins/\($n)")' \
  "$CODEX_MARKETPLACE_JSON" >/dev/null || fail "Codex marketplace entry is missing"

echo "$NAME manifest checks passed"
