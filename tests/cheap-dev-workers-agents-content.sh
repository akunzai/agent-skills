#!/usr/bin/env bash
set -euo pipefail

# Native seam checks only. Cross-runtime parity used to be asserted here with
# phrase greps; it is now structural, because both artifact sets are projected
# from plugins/cheap-dev-workers/roles/ and every entry must produce prose for
# both runtimes. See tests/cheap-dev-workers-roles-render.sh for the canonical
# layer, and the plugin's AGENTS.md for what these checks do not prove.

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PLUGIN_DIR="$ROOT_DIR/plugins/cheap-dev-workers"

fail() {
  echo "cheap-dev-workers agents content check failed: $*" >&2
  exit 1
}

ROLES=(repo-explorer evidence-collector log-summarizer)

for role in "${ROLES[@]}"; do
  md="$PLUGIN_DIR/agents/$role.md"
  agy="$PLUGIN_DIR/antigravity-agents/$role.md"
  toml="$PLUGIN_DIR/codex-agents/$role.toml"
  [ -f "$md" ] || fail "$role is missing its Claude definition"
  [ -f "$agy" ] || fail "$role is missing its Antigravity definition"
  [ -f "$toml" ] || fail "$role is missing its Codex definition"

  # --- all runtimes leave model and effort selection to the caller ---
  ! grep -q '^model:' "$md" || fail "$role Claude model must remain runtime-selected"
  ! grep -q '^effort:' "$md" || fail "$role Claude effort must remain inherited"
  ! grep -q '^model:' "$agy" || fail "$role Antigravity model must remain runtime-selected"
  ! grep -q '^effort:' "$agy" || fail "$role Antigravity effort must remain inherited"
  ! grep -q '^model = ' "$toml" || fail "$role Codex model must remain runtime-selected"
  ! grep -q '^model_reasoning_effort = ' "$toml" \
    || fail "$role Codex reasoning effort must remain runtime-selected"

  # --- the description is the only routing surface the runtimes expose ---
  grep -qi 'cheapest.*capable' < <(tr -s '[:space:]' ' ' < "$md") \
    || fail "$role Claude description lacks dynamic cost routing"
  grep -qi 'prefer this over a general-purpose agent' < <(tr -s '[:space:]' ' ' < "$md") \
    || fail "$role Claude description lacks the generic-agent routing preference"
  grep -qi 'cheapest.*capable' < <(tr -s '[:space:]' ' ' < "$agy") \
    || fail "$role Antigravity description lacks dynamic cost routing"
  grep -qi 'prefer this over a general-purpose agent' < <(tr -s '[:space:]' ' ' < "$agy") \
    || fail "$role Antigravity description lacks the generic-agent routing preference"
  grep -qi 'prefer over a generic worker' < <(tr -s '[:space:]' ' ' < "$toml") \
    || fail "$role Codex description lacks the generic-agent routing preference"

  # --- Antigravity roles are subagent-only leaf workers ---
  grep -q '^subagent: true$' "$agy" || fail "$role Antigravity must set subagent: true"
  grep -q '^mainAgent: false$' "$agy" || fail "$role Antigravity must set mainAgent: false"
  ! grep -q '^permissionMode:' "$agy" || fail "$role Antigravity must not carry permissionMode"
  ! grep -q 'invoke_subagent' "$agy" || fail "$role Antigravity must remain a leaf role"

  # --- Claude plugin subagents cannot nest, so no role may claim otherwise ---
  ! grep -q '^tools:.*Agent' "$md" || fail "$role claims unsupported Claude nesting"

  # --- required Codex fields ---
  grep -q '^name = ' "$toml" || fail "$toml is missing a name field"
  grep -q '^description = ' "$toml" || fail "$toml is missing a description field"
  grep -q '^developer_instructions = """$' "$toml" \
    || fail "$toml is missing a developer_instructions block"
done

# --- one capability, three native permission fields; they must not diverge ---
expect_permissions() {
  local role="$1" tools="$2" sandbox="$3" agy_tools="$4"
  grep -q "^tools: $tools\$" "$PLUGIN_DIR/agents/$role.md" \
    || fail "$role Claude tools must be exactly '$tools'"
  grep -q "^sandbox_mode = \"$sandbox\"\$" "$PLUGIN_DIR/codex-agents/$role.toml" \
    || fail "$role Codex sandbox_mode must be exactly '$sandbox'"
  ! grep -q '^permissionMode:' "$PLUGIN_DIR/agents/$role.md" \
    || fail "$role must not carry permissionMode"
  local actual_agy_tools
  actual_agy_tools="$(awk '
    /^tools:$/ { in_tools = 1; next }
    in_tools && /^  - / { print substr($0, 5); next }
    in_tools { exit }
  ' "$PLUGIN_DIR/antigravity-agents/$role.md" | paste -sd, -)"
  [ "$actual_agy_tools" = "$agy_tools" ] \
    || fail "$role Antigravity tools must be '$agy_tools', got '$actual_agy_tools'"
}
expect_permissions repo-explorer 'Read, Grep, Glob' read-only 'read_file,run_command'
expect_permissions log-summarizer 'Read' read-only 'read_file'
expect_permissions evidence-collector 'Bash, Read' workspace-write 'run_command,read_file'

# --- the routing layer these roles plug into is documented, not inferred ---
grep -q 'cheap-dev-workers:<role>' "$PLUGIN_DIR/AGENTS.md" \
  || fail "Claude qualified dispatch adapter is undocumented"
grep -q 'Skills request roles' "$PLUGIN_DIR/AGENTS.md" \
  || fail "portable skill routing layer is undocumented"
grep -q 'do not support.*hooks.*permissionMode' "$PLUGIN_DIR/AGENTS.md" \
  || fail "Claude plugin permission limitation is undocumented"
grep -qi 'Choose the role before the model' "$PLUGIN_DIR/AGENTS.md" \
  || fail "role-before-model routing order is undocumented"
grep -qi "State the preference in each role's .description." "$PLUGIN_DIR/AGENTS.md" \
  || fail "description-carries-the-preference rule is undocumented"

echo "cheap-dev-workers agents content checks passed"
