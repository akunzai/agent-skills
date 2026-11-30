#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT_DIR/plugins/codexbar-quota-handoff/scripts/remove-host.sh"

fail() {
  echo "codexbar-quota-handoff uninstall check failed: $*" >&2
  exit 1
}

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT
unset CODEXBAR_CONFIG
FAKE_HOME="$TMP_DIR/home"
CONFIG_HOME="$FAKE_HOME/.config"
DATA_HOME="$FAKE_HOME/xdg-data"
STATE_HOME="$FAKE_HOME/xdg-state"
RUNTIME_ROOT="$DATA_HOME/codexbar-quota-handoff"
STATE_DIR="$STATE_HOME/codexbar-quota-handoff"
mkdir -p "$FAKE_HOME/.codexbar" "$FAKE_HOME/.grok/hooks" "$RUNTIME_ROOT/scripts" "$STATE_DIR"
touch "$RUNTIME_ROOT/scripts/codexbar-quota-flag.sh" \
  "$STATE_DIR/quota-low-claude.json" \
  "$FAKE_HOME/.grok/hooks/codexbar-quota-reminder.sh"
echo '{"hooks":{"Stop":[]}}' >"$FAKE_HOME/.grok/hooks/codexbar-quota-handoff.json"
echo '{"hooks":{"SessionStart":[]}}' >"$FAKE_HOME/.grok/hooks/herdr.json"

cat >"$FAKE_HOME/.codexbar/config.json" <<'EOF'
{"hooks":{"enabled":true,"events":[
  {"id":"agent-skills-codexbar-quota-handoff-claude","provider":"claude"},
  {"id":"agent-skills-codexbar-quota-handoff-grok","provider":"grok"},
  {"id":"agent-skills-codexbar-quota-handoff-codex","provider":"codex"},
  {"id":"agent-skills-codexbar-quota-handoff-copilot","provider":"copilot"},
  {"id":"agent-skills-codexbar-quota-handoff-cursor","provider":"cursor"},
  {"id":"someone-elses-rule","provider":"claude"}
]}}
EOF

HOME="$FAKE_HOME" XDG_CONFIG_HOME="$CONFIG_HOME" XDG_DATA_HOME="$DATA_HOME" XDG_STATE_HOME="$STATE_HOME" bash "$SCRIPT" >/dev/null
[ ! -e "$RUNTIME_ROOT" ] || fail "runtime helper directory was not removed"
[ ! -e "$STATE_DIR" ] || fail "state directory was not removed"
[ ! -e "$FAKE_HOME/.grok/hooks/codexbar-quota-handoff.json" ] \
  || fail "owned Grok global hook was not removed"
[ ! -e "$FAKE_HOME/.grok/hooks/codexbar-quota-reminder.sh" ] \
  || fail "owned Grok reminder script was not removed"
[ -f "$FAKE_HOME/.grok/hooks/herdr.json" ] \
  || fail "uninstall removed an unrelated Grok hook file"
REMAINING_IDS="$(jq -r '.hooks.events[].id' "$FAKE_HOME/.codexbar/config.json")"
[ "$REMAINING_IDS" = "someone-elses-rule" ] || fail "unrelated CodexBar rule did not survive"
# --keep-state preserves state while removing every host integration.
KEEP_HOME="$TMP_DIR/keep-home"
KEEP_DATA="$KEEP_HOME/data"
KEEP_STATE="$KEEP_HOME/state/codexbar-quota-handoff"
mkdir -p "$KEEP_DATA/codexbar-quota-handoff/scripts" "$KEEP_STATE"
touch "$KEEP_DATA/codexbar-quota-handoff/scripts/codexbar-quota-flag.sh" "$KEEP_STATE/quota-low-claude.json"
HOME="$KEEP_HOME" XDG_CONFIG_HOME="$KEEP_HOME/.config" XDG_DATA_HOME="$KEEP_DATA" XDG_STATE_HOME="$KEEP_HOME/state" \
  bash "$SCRIPT" --keep-state >/dev/null
[ -f "$KEEP_STATE/quota-low-claude.json" ] || fail "--keep-state removed quota state"
[ ! -e "$KEEP_DATA/codexbar-quota-handoff" ] || fail "--keep-state preserved runtime helpers"

# A symlinked CodexBar config keeps its link while the target is cleaned.
SYMLINK_HOME="$TMP_DIR/symlink-home"
SYMLINK_TARGET="$TMP_DIR/symlink-config.json"
mkdir -p "$SYMLINK_HOME/.codexbar"
echo '{"hooks":{"events":[{"id":"agent-skills-codexbar-quota-handoff-claude"}]}}' >"$SYMLINK_TARGET"
ln -s "$SYMLINK_TARGET" "$SYMLINK_HOME/.codexbar/config.json"
HOME="$SYMLINK_HOME" XDG_CONFIG_HOME="$SYMLINK_HOME/.config" bash "$SCRIPT" --keep-state >/dev/null
[ -L "$SYMLINK_HOME/.codexbar/config.json" ] || fail "uninstall replaced a symlinked CodexBar config"
[ "$(jq '.hooks.events | length' "$SYMLINK_TARGET")" -eq 0 ] \
  || fail "uninstall did not update the symlinked CodexBar config target"

# Removal from $XDG_CONFIG_HOME/codexbar/config.json and CODEXBAR_CONFIG.
XDG_UNINSTALL_HOME="$TMP_DIR/xdg-uninstall"
mkdir -p "$XDG_UNINSTALL_HOME/.config/codexbar"
cat >"$XDG_UNINSTALL_HOME/.config/codexbar/config.json" <<'EOF'
{"hooks":{"enabled":true,"events":[
  {"id":"agent-skills-codexbar-quota-handoff-antigravity","provider":"antigravity"},
  {"id":"someone-elses-rule","provider":"claude"}
]}}
EOF
HOME="$XDG_UNINSTALL_HOME" XDG_CONFIG_HOME="$XDG_UNINSTALL_HOME/.config" \
  XDG_DATA_HOME="$XDG_UNINSTALL_HOME/data" XDG_STATE_HOME="$XDG_UNINSTALL_HOME/state" \
  bash "$SCRIPT" --runtime antigravity >/dev/null
[ "$(jq -r '.hooks.events[].id' "$XDG_UNINSTALL_HOME/.config/codexbar/config.json")" = "someone-elses-rule" ] \
  || fail "uninstall did not remove rule from XDG CodexBar config"

OVERRIDE_UNINSTALL="$TMP_DIR/override-uninstall.json"
cat >"$OVERRIDE_UNINSTALL" <<'EOF'
{"hooks":{"enabled":true,"events":[
  {"id":"agent-skills-codexbar-quota-handoff-claude","provider":"claude"},
  {"id":"keep-rule","provider":"codex"}
]}}
EOF
CODEXBAR_CONFIG="$OVERRIDE_UNINSTALL" HOME="$XDG_UNINSTALL_HOME" XDG_CONFIG_HOME="$XDG_UNINSTALL_HOME/.config" \
  XDG_DATA_HOME="$XDG_UNINSTALL_HOME/data" XDG_STATE_HOME="$XDG_UNINSTALL_HOME/state" \
  bash "$SCRIPT" >/dev/null
[ "$(jq -r '.hooks.events[].id' "$OVERRIDE_UNINSTALL")" = "keep-rule" ] \
  || fail "uninstall did not honor CODEXBAR_CONFIG"

# Help is side-effect free and relative XDG paths are rejected.
HELP_HOME="$TMP_DIR/help-home"
HOME="$HELP_HOME" bash "$SCRIPT" --help >/dev/null
[ ! -e "$HELP_HOME" ] || fail "--help created files"
if HOME="$TMP_DIR/bad-home" XDG_DATA_HOME=relative bash "$SCRIPT" >/dev/null 2>&1; then
  fail "relative XDG_DATA_HOME should fail"
fi

echo "codexbar-quota-handoff uninstall checks passed"
