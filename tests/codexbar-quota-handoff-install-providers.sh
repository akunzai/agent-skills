#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT_DIR/plugins/codexbar-quota-handoff/scripts/configure-host.sh"

fail() {
  echo "codexbar-quota-handoff install-providers check failed: $*" >&2
  exit 1
}

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT
unset CODEXBAR_CONFIG

# A stub `codexbar` on PATH: `guard` reports every provider reachable, and
# nothing else is ever called (claude/grok/codex/copilot/cursor-agent are only
# detected via `command -v`, never actually invoked, so plain no-op stubs are
# enough).
STUB_BIN="$TMP_DIR/stub-bin"
mkdir -p "$STUB_BIN"
cat >"$STUB_BIN/codexbar" <<'STUB'
#!/usr/bin/env bash
if [ "$1" = "guard" ]; then
  echo '{"decision":"ok","unavailableReason":null}'
  exit 0
fi
exit 1
STUB
chmod +x "$STUB_BIN/codexbar"

# jq must still resolve; carry the real one onto the stub PATH by symlink.
REAL_JQ="$(command -v jq)" || fail "jq is required to run this test"
ln -s "$REAL_JQ" "$STUB_BIN/jq"

TOOL_BIN="$TMP_DIR/tool-bin"
mkdir -p "$TOOL_BIN"
for tool in claude grok codex copilot agy; do
  printf '#!/usr/bin/env bash\nexit 0\n' >"$TOOL_BIN/$tool"
  chmod +x "$TOOL_BIN/$tool"
done

# Runs the host configurator with only the named stub tools (plus codexbar/jq) on PATH.
# Pass no tool names to simulate none of claude/grok/codex/copilot/cursor-agent
# being installed.
# Extra args after the tool list are forwarded to the helper.
run_install() {
  local fake_home="$1"
  shift
  mkdir -p "$fake_home/.codexbar"
  echo '{"hooks":{"enabled":false,"events":[]}}' >"$fake_home/.codexbar/config.json"

  local tools=()
  local setup_args=()
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --*)
        setup_args+=("$@")
        break
        ;;
      *)
        tools+=("$1")
        shift
        ;;
    esac
  done

  local tool_dir="$TMP_DIR/tools-$$-$RANDOM"
  mkdir -p "$tool_dir"
  for tool in "${tools[@]+"${tools[@]}"}"; do
    ln -s "$TOOL_BIN/$tool" "$tool_dir/$tool"
  done

  PATH="$tool_dir:$STUB_BIN:/usr/bin:/bin:/usr/sbin:/sbin" \
    HOME="$fake_home" \
    XDG_CONFIG_HOME="$fake_home/.config" \
    XDG_DATA_HOME="$fake_home/xdg-data" \
    XDG_STATE_HOME="$fake_home/xdg-state" \
    bash "$SCRIPT" "${setup_args[@]+"${setup_args[@]}"}"
}

configured_providers() {
  local fake_home="$1"
  "$STUB_BIN/jq" -r '.hooks.events[]?.provider' "$fake_home/.codexbar/config.json" 2>/dev/null | sort | paste -sd, -
}

# --- only claude on PATH: only claude gets a CodexBar rule ---
CLAUDE_ONLY_HOME="$TMP_DIR/claude-only"
mkdir -p "$CLAUDE_ONLY_HOME"
run_install "$CLAUDE_ONLY_HOME" claude >/dev/null
ACTUAL="$(configured_providers "$CLAUDE_ONLY_HOME")"
[ "$ACTUAL" = "claude" ] || fail "with only claude on PATH, expected only 'claude' configured, got: $ACTUAL"

# --- only copilot on PATH: only copilot gets a CodexBar rule. Copilot needs
#     no Copilot-specific manifest (it reads .claude-plugin/marketplace.json
#     and .claude-plugin/plugin.json directly), so detection is the only
#     provider-specific work setup.sh does for it. ---
COPILOT_ONLY_HOME="$TMP_DIR/copilot-only"
mkdir -p "$COPILOT_ONLY_HOME"
run_install "$COPILOT_ONLY_HOME" copilot >/dev/null
ACTUAL="$(configured_providers "$COPILOT_ONLY_HOME")"
[ "$ACTUAL" = "copilot" ] || fail "with only copilot on PATH, expected only 'copilot' configured, got: $ACTUAL"
[ ! -e "$COPILOT_ONLY_HOME/.grok/hooks/codexbar-quota-handoff.json" ] \
  || fail "setup wrote a Grok global hook when only copilot was on PATH"

# --- only agy on PATH: only antigravity gets a CodexBar rule ---
AGY_ONLY_HOME="$TMP_DIR/agy-only"
mkdir -p "$AGY_ONLY_HOME"
run_install "$AGY_ONLY_HOME" agy >/dev/null
ACTUAL="$(configured_providers "$AGY_ONLY_HOME")"
[ "$ACTUAL" = "antigravity" ] || fail "with only agy on PATH, expected only 'antigravity' configured, got: $ACTUAL"

# --- all tools on PATH, including grok: grok is not a CodexBar provider ---
ALL_TOOLS_HOME="$TMP_DIR/all-tools"
run_install "$ALL_TOOLS_HOME" agy claude grok codex copilot >/dev/null
ACTUAL="$(configured_providers "$ALL_TOOLS_HOME")"
[ "$ACTUAL" = "antigravity,claude,codex,copilot" ] || fail "with grok on PATH, expected no grok CodexBar provider, got: $ACTUAL"
[ ! -e "$ALL_TOOLS_HOME/.grok/hooks/codexbar-quota-handoff.json" ] \
  || fail "setup wrote a Grok global hook when grok is no longer a supported runtime"
[ ! -e "$ALL_TOOLS_HOME/.grok/hooks/codexbar-quota-reminder.sh" ] \
  || fail "setup wrote a Grok reminder script when grok is no longer a supported runtime"

RUNTIME_DIR="$ALL_TOOLS_HOME/xdg-data/codexbar-quota-handoff/scripts"
helper="codexbar-quota-flag.sh"
[ -x "$RUNTIME_DIR/$helper" ] || fail "expected executable installed helper: $helper"
cmp "$ROOT_DIR/plugins/codexbar-quota-handoff/scripts/$helper" "$RUNTIME_DIR/$helper" \
  || fail "installed helper differs from repository source: $helper"
EXPECTED_STATE_DIR="$ALL_TOOLS_HOME/xdg-state/codexbar-quota-handoff"
# shellcheck disable=SC2016
"$STUB_BIN/jq" -e --arg exe "$RUNTIME_DIR/codexbar-quota-flag.sh" --arg state "$EXPECTED_STATE_DIR" '
  all(.hooks.events[]; .executable == $exe and .arguments == [.provider, $state])
' "$ALL_TOOLS_HOME/.codexbar/config.json" >/dev/null \
  || fail "CodexBar rules do not use the installed helper and explicit state directory"
[ ! -e "$ALL_TOOLS_HOME/.claude/skills/codexbar-quota-handoff" ] \
  || fail "setup must not install the legacy Claude skill symlink"

# --- leftover Grok global hooks from older installs are removed; foreign files stay ---
LEFTOVER_HOME="$TMP_DIR/leftover-grok"
mkdir -p "$LEFTOVER_HOME/.grok/hooks"
echo '{"hooks":{"Stop":[]}}' >"$LEFTOVER_HOME/.grok/hooks/codexbar-quota-handoff.json"
printf '#!/usr/bin/env bash\nexit 0\n' >"$LEFTOVER_HOME/.grok/hooks/codexbar-quota-reminder.sh"
chmod +x "$LEFTOVER_HOME/.grok/hooks/codexbar-quota-reminder.sh"
echo '{"hooks":{"SessionStart":[]}}' >"$LEFTOVER_HOME/.grok/hooks/herdr.json"
printf '#!/usr/bin/env bash\nexit 0\n' >"$LEFTOVER_HOME/.grok/hooks/herdr-agent-state.sh"
chmod +x "$LEFTOVER_HOME/.grok/hooks/herdr-agent-state.sh"
run_install "$LEFTOVER_HOME" claude >/dev/null
[ ! -e "$LEFTOVER_HOME/.grok/hooks/codexbar-quota-handoff.json" ] \
  || fail "setup left a leftover Grok global hook in place"
[ ! -e "$LEFTOVER_HOME/.grok/hooks/codexbar-quota-reminder.sh" ] \
  || fail "setup left a leftover Grok reminder script in place"
ACTUAL="$("$STUB_BIN/jq" -c . "$LEFTOVER_HOME/.grok/hooks/herdr.json")"
[ "$ACTUAL" = '{"hooks":{"SessionStart":[]}}' ] \
  || fail "setup overwrote an unrelated Grok hook file"
[ -x "$LEFTOVER_HOME/.grok/hooks/herdr-agent-state.sh" ] \
  || fail "setup removed an unrelated Grok script file"
ACTUAL="$(configured_providers "$LEFTOVER_HOME")"
[ "$ACTUAL" = "claude" ] || fail "leftover grok hooks must not add a grok CodexBar provider, got: $ACTUAL"

# --- grok on PATH does not configure a CodexBar grok provider or write hooks ---
GROK_ONLY_HOME="$TMP_DIR/grok-only"
run_install "$GROK_ONLY_HOME" grok >/dev/null
ACTUAL="$(configured_providers "$GROK_ONLY_HOME")"
[ -z "$ACTUAL" ] || fail "with only grok on PATH, expected no providers configured, got: $ACTUAL"
[ ! -e "$GROK_ONLY_HOME/.grok/hooks/codexbar-quota-handoff.json" ] \
  || fail "setup wrote a Grok global hook when only grok was on PATH"
[ ! -e "$GROK_ONLY_HOME/.grok/hooks/codexbar-quota-reminder.sh" ] \
  || fail "setup wrote a Grok reminder script when only grok was on PATH"

# --- an existing CodexBar grok rule is stripped when another provider is configured ---
STRIP_HOME="$TMP_DIR/strip-grok"
mkdir -p "$STRIP_HOME/.codexbar" "$STRIP_HOME/.grok/hooks"
cat >"$STRIP_HOME/.codexbar/config.json" <<'EOF'
{"hooks":{"enabled":true,"events":[
  {"id":"agent-skills-codexbar-quota-handoff-grok","provider":"grok"},
  {"id":"someone-elses-rule","provider":"claude"}
]}}
EOF
STRIP_TOOLS="$TMP_DIR/strip-tools"
mkdir -p "$STRIP_TOOLS"
ln -s "$TOOL_BIN/claude" "$STRIP_TOOLS/claude"
PATH="$STRIP_TOOLS:$STUB_BIN:/usr/bin:/bin:/usr/sbin:/sbin" \
  HOME="$STRIP_HOME" \
  XDG_CONFIG_HOME="$STRIP_HOME/.config" \
  XDG_DATA_HOME="$STRIP_HOME/xdg-data" \
  XDG_STATE_HOME="$STRIP_HOME/xdg-state" \
  bash "$SCRIPT" >/dev/null
IDS="$("$STUB_BIN/jq" -r '.hooks.events[].id' "$STRIP_HOME/.codexbar/config.json" | sort | paste -sd, -)"
[ "$IDS" = "agent-skills-codexbar-quota-handoff-claude,someone-elses-rule" ] \
  || fail "setup should strip the leftover grok CodexBar rule and keep others, got: $IDS"

# --- none of the four tools on PATH: CodexBar's config is left untouched
#     (no backup file, no rules merged in) ---
NO_TOOLS_HOME="$TMP_DIR/no-tools"
mkdir -p "$NO_TOOLS_HOME"
run_install "$NO_TOOLS_HOME" >/dev/null
ACTUAL="$(configured_providers "$NO_TOOLS_HOME")"
[ -z "$ACTUAL" ] || fail "with no tools on PATH, expected no providers configured, got: $ACTUAL"
BACKUP_COUNT="$(find "$NO_TOOLS_HOME/.codexbar" -name 'config.json.bak.*' | wc -l | tr -d ' ')"
[ "$BACKUP_COUNT" -eq 0 ] || fail "with no tools on PATH, expected no backup file to be created, found $BACKUP_COUNT"
[ -x "$NO_TOOLS_HOME/xdg-data/codexbar-quota-handoff/scripts/codexbar-quota-flag.sh" ] \
  || fail "shared helpers should be installed even when no provider CLI is detected"

# --- a symlinked CodexBar config remains a symlink while its target is updated ---
SYMLINK_HOME="$TMP_DIR/symlink-home"
SYMLINK_TARGET="$TMP_DIR/symlink-config.json"
mkdir -p "$SYMLINK_HOME/.codexbar"
echo '{"hooks":{"enabled":false,"events":[]}}' >"$SYMLINK_TARGET"
ln -s "$SYMLINK_TARGET" "$SYMLINK_HOME/.codexbar/config.json"
SYMLINK_TOOLS="$TMP_DIR/symlink-tools"
mkdir -p "$SYMLINK_TOOLS"
ln -s "$TOOL_BIN/claude" "$SYMLINK_TOOLS/claude"
PATH="$SYMLINK_TOOLS:$STUB_BIN:/usr/bin:/bin:/usr/sbin:/sbin" HOME="$SYMLINK_HOME" \
  XDG_CONFIG_HOME="$SYMLINK_HOME/.config" \
  bash "$SCRIPT" >/dev/null
[ -L "$SYMLINK_HOME/.codexbar/config.json" ] || fail "setup replaced a symlinked CodexBar config"
[ "$(jq -r '.hooks.events[0].provider' "$SYMLINK_TARGET")" = claude ] \
  || fail "setup did not update the symlinked CodexBar config target"

# --- re-running is a no-op while rules are intact, and restores dropped rules ---
REPAIR_HOME="$TMP_DIR/repair"
run_install "$REPAIR_HOME" claude >/dev/null
BACKUPS_BEFORE="$(find "$REPAIR_HOME/.codexbar" -name 'config.json.bak.*' | wc -l | tr -d ' ')"
run_install_again() {
  PATH="$TMP_DIR/tools-repair:$STUB_BIN:/usr/bin:/bin:/usr/sbin:/sbin" \
    HOME="$REPAIR_HOME" XDG_CONFIG_HOME="$REPAIR_HOME/.config" \
    XDG_DATA_HOME="$REPAIR_HOME/xdg-data" \
    XDG_STATE_HOME="$REPAIR_HOME/xdg-state" bash "$SCRIPT"
}
mkdir -p "$TMP_DIR/tools-repair"
ln -s "$TOOL_BIN/claude" "$TMP_DIR/tools-repair/claude"
run_install_again >/dev/null
BACKUPS_AFTER="$(find "$REPAIR_HOME/.codexbar" -name 'config.json.bak.*' | wc -l | tr -d ' ')"
[ "$BACKUPS_BEFORE" = "$BACKUPS_AFTER" ] || fail "re-run with intact rules rewrote the config"
"$STUB_BIN/jq" '.hooks.events = []' "$REPAIR_HOME/.codexbar/config.json" >"$TMP_DIR/dropped.json"
cp "$TMP_DIR/dropped.json" "$REPAIR_HOME/.codexbar/config.json"
run_install_again >/dev/null
[ "$(configured_providers "$REPAIR_HOME")" = claude ] || fail "re-run did not restore dropped CodexBar rules"

# --- --runtime limits rules; removing one runtime keeps the others and the helper ---
RT_HOME="$TMP_DIR/runtime-scoped"
run_install "$RT_HOME" claude codex copilot --runtime claude >/dev/null
[ "$(configured_providers "$RT_HOME")" = "claude" ] \
  || fail "--runtime claude should configure only claude, got: $(configured_providers "$RT_HOME")"
REMOVE="$ROOT_DIR/plugins/codexbar-quota-handoff/scripts/remove-host.sh"
PATH="$STUB_BIN:/usr/bin:/bin:/usr/sbin:/sbin" HOME="$RT_HOME" XDG_CONFIG_HOME="$RT_HOME/.config" \
  XDG_DATA_HOME="$RT_HOME/xdg-data" XDG_STATE_HOME="$RT_HOME/xdg-state" bash "$REMOVE" --runtime codex >/dev/null
[ "$(configured_providers "$RT_HOME")" = "claude" ] || fail "removing codex touched other rules"
[ -x "$RT_HOME/xdg-data/codexbar-quota-handoff/scripts/codexbar-quota-flag.sh" ] \
  || fail "removing one runtime deleted the shared helper"
PATH="$STUB_BIN:/usr/bin:/bin:/usr/sbin:/sbin" HOME="$RT_HOME" XDG_CONFIG_HOME="$RT_HOME/.config" \
  XDG_DATA_HOME="$RT_HOME/xdg-data" XDG_STATE_HOME="$RT_HOME/xdg-state" bash "$REMOVE" --runtime claude >/dev/null
[ -z "$(configured_providers "$RT_HOME")" ] || fail "removing claude left rules behind"
[ ! -e "$RT_HOME/xdg-data/codexbar-quota-handoff" ] || fail "removing the last runtime kept the helper"

# --- modern default ~/.config/codexbar/config.json (XDG unset, or relative XDG ignored) ---
DEFAULT_XDG_HOME="$TMP_DIR/default-xdg"
DEFAULT_TOOLS="$TMP_DIR/tools-default-xdg"
mkdir -p "$DEFAULT_XDG_HOME/.config/codexbar" "$DEFAULT_TOOLS"
ln -s "$TOOL_BIN/claude" "$DEFAULT_TOOLS/claude"
echo '{"hooks":{"enabled":false,"events":[]}}' >"$DEFAULT_XDG_HOME/.config/codexbar/config.json"
env -u XDG_CONFIG_HOME PATH="$DEFAULT_TOOLS:$STUB_BIN:/usr/bin:/bin:/usr/sbin:/sbin" \
  HOME="$DEFAULT_XDG_HOME" XDG_DATA_HOME="$DEFAULT_XDG_HOME/xdg-data" \
  XDG_STATE_HOME="$DEFAULT_XDG_HOME/xdg-state" bash "$SCRIPT" >/dev/null
[ "$("$STUB_BIN/jq" -r '.hooks.events[]?.provider' "$DEFAULT_XDG_HOME/.config/codexbar/config.json")" = "claude" ] \
  || fail "with XDG_CONFIG_HOME unset, expected ~/.config/codexbar/config.json to be updated"

echo '{"hooks":{"enabled":false,"events":[]}}' >"$DEFAULT_XDG_HOME/.config/codexbar/config.json"
PATH="$DEFAULT_TOOLS:$STUB_BIN:/usr/bin:/bin:/usr/sbin:/sbin" \
  HOME="$DEFAULT_XDG_HOME" XDG_CONFIG_HOME="relative/config" \
  XDG_DATA_HOME="$DEFAULT_XDG_HOME/xdg-data" XDG_STATE_HOME="$DEFAULT_XDG_HOME/xdg-state" \
  bash "$SCRIPT" >/dev/null
[ "$("$STUB_BIN/jq" -r '.hooks.events[]?.provider' "$DEFAULT_XDG_HOME/.config/codexbar/config.json")" = "claude" ] \
  || fail "with relative XDG_CONFIG_HOME, expected ~/.config/codexbar/config.json to be used"

# --- custom absolute $XDG_CONFIG_HOME/codexbar/config.json ---
CUSTOM_XDG_HOME="$TMP_DIR/custom-xdg"
CUSTOM_XDG_CFG="$TMP_DIR/custom-xdg-cfg"
mkdir -p "$CUSTOM_XDG_CFG/codexbar"
echo '{"hooks":{"enabled":false,"events":[]}}' >"$CUSTOM_XDG_CFG/codexbar/config.json"
PATH="$DEFAULT_TOOLS:$STUB_BIN:/usr/bin:/bin:/usr/sbin:/sbin" \
  HOME="$CUSTOM_XDG_HOME" XDG_CONFIG_HOME="$CUSTOM_XDG_CFG" \
  XDG_DATA_HOME="$CUSTOM_XDG_HOME/xdg-data" XDG_STATE_HOME="$CUSTOM_XDG_HOME/xdg-state" \
  bash "$SCRIPT" >/dev/null
[ "$("$STUB_BIN/jq" -r '.hooks.events[]?.provider' "$CUSTOM_XDG_CFG/codexbar/config.json")" = "claude" ] \
  || fail "with custom XDG_CONFIG_HOME, expected \$XDG_CONFIG_HOME/codexbar/config.json to be updated"

# --- precedence: XDG config wins over legacy ~/.codexbar/config.json when both exist ---
PRECEDENCE_HOME="$TMP_DIR/precedence"
mkdir -p "$PRECEDENCE_HOME/.config/codexbar" "$PRECEDENCE_HOME/.codexbar"
echo '{"hooks":{"enabled":false,"events":[]}}' >"$PRECEDENCE_HOME/.config/codexbar/config.json"
echo '{"hooks":{"enabled":false,"events":[]}}' >"$PRECEDENCE_HOME/.codexbar/config.json"
PATH="$DEFAULT_TOOLS:$STUB_BIN:/usr/bin:/bin:/usr/sbin:/sbin" \
  HOME="$PRECEDENCE_HOME" XDG_CONFIG_HOME="$PRECEDENCE_HOME/.config" \
  XDG_DATA_HOME="$PRECEDENCE_HOME/xdg-data" XDG_STATE_HOME="$PRECEDENCE_HOME/xdg-state" \
  bash "$SCRIPT" >/dev/null
[ "$("$STUB_BIN/jq" -r '.hooks.events[]?.provider' "$PRECEDENCE_HOME/.config/codexbar/config.json")" = "claude" ] \
  || fail "XDG config should be updated when both XDG and legacy configs exist"
[ "$("$STUB_BIN/jq" '.hooks.events | length' "$PRECEDENCE_HOME/.codexbar/config.json")" -eq 0 ] \
  || fail "legacy ~/.codexbar/config.json should remain untouched when XDG config exists"

# --- CODEXBAR_CONFIG overrides both XDG and legacy paths ---
OVERRIDE_PATH="$TMP_DIR/override-codexbar.json"
echo '{"hooks":{"enabled":false,"events":[]}}' >"$OVERRIDE_PATH"
PATH="$DEFAULT_TOOLS:$STUB_BIN:/usr/bin:/bin:/usr/sbin:/sbin" \
  HOME="$PRECEDENCE_HOME" XDG_CONFIG_HOME="$PRECEDENCE_HOME/.config" \
  CODEXBAR_CONFIG="$OVERRIDE_PATH" \
  XDG_DATA_HOME="$PRECEDENCE_HOME/xdg-data" XDG_STATE_HOME="$PRECEDENCE_HOME/xdg-state" \
  bash "$SCRIPT" >/dev/null
[ "$("$STUB_BIN/jq" -r '.hooks.events[]?.provider' "$OVERRIDE_PATH")" = "claude" ] \
  || fail "CODEXBAR_CONFIG override should be updated"

echo "codexbar-quota-handoff install-providers checks passed"
