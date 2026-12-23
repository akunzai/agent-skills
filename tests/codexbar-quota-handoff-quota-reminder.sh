#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT_DIR/plugins/codexbar-quota-handoff/scripts/quota-reminder.sh"
PROJ_MEMORY_PATH="$ROOT_DIR/skills/agents-memory/scripts/proj-memory-path.sh"

fail() {
  echo "codexbar-quota-handoff quota-reminder check failed: $*" >&2
  exit 1
}

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

# Isolated HOME so dest probing never sees the developer's real agents-memory skill.
EMPTY_HOME="$TMP_DIR/empty-home"
WORK_DIR="$TMP_DIR/work"
mkdir -p "$EMPTY_HOME" "$WORK_DIR"

# Portable epoch -> ISO8601 UTC formatting (GNU `date -d @epoch`, then
# BSD/macOS `date -r epoch`), so resetAt stays relative to "now" instead of
# a hardcoded date that eventually falls into the past and gets treated as
# stale by the script's own expiry check below.
iso_at() {
  local epoch="$1"
  date -u -d "@$epoch" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null \
    || date -u -r "$epoch" +%Y-%m-%dT%H:%M:%SZ
}

NOW_EPOCH="$(date -u +%s)"
FUTURE_RESET_AT="$(iso_at $((NOW_EPOCH + 3600)))"
PAST_RESET_AT="$(iso_at $((NOW_EPOCH - 3600)))"
TODAY="$(date +%Y-%m-%d)"

FIXTURE="{\"event\":\"quota_low\",\"provider\":\"claude\",\"resetAt\":\"$FUTURE_RESET_AT\",\"timestamp\":\"2026-08-12T15:32:00Z\",\"usagePercent\":0.93,\"window\":\"session\"}"

assert_procedure() {
  local stderr_output="$1" label="$2"
  case "$stderr_output" in
    *session*) ;;
    *) fail "[$label] reminder text does not mention the window (got: $stderr_output)" ;;
  esac
  case "$stderr_output" in
    *93*) ;;
    *) fail "[$label] reminder text does not mention the usage percentage (got: $stderr_output)" ;;
  esac
  case "$stderr_output" in
    *"handoff document"*) ;;
    *) fail "[$label] reminder text does not mention handoff document (got: $stderr_output)" ;;
  esac
  case "$stderr_output" in
    *"Then stop"*) ;;
    *) fail "[$label] reminder text does not mention Then stop (got: $stderr_output)" ;;
  esac
  case "$stderr_output" in
    *"Do not invoke agents-memory"*) ;;
    *) fail "[$label] reminder text does not mention Do not invoke agents-memory (got: $stderr_output)" ;;
  esac
  case "$stderr_output" in
    *'/handoff'*) fail "[$label] reminder text still mentions /handoff (got: $stderr_output)" ;;
  esac
  # Literal Codex command string, not an expansion.
  # shellcheck disable=SC2016
  local dollar_handoff='$handoff'
  case "$stderr_output" in
    *"$dollar_handoff"*) fail "[$label] reminder text still mentions \$handoff (got: $stderr_output)" ;;
  esac
}

run_reminder() {
  local home="$1" work="$2" flag_path="$3"
  shift 3
  local extra_env=("$@")
  # Drop host-detection vars from the calling environment (this test itself
  # may run under Copilot/Codex/Grok Build) so the default case is Claude unless
  # extra_env puts them back.
  (cd "$work" && env -u ANTIGRAVITY_AGENT -u ANTIGRAVITY_CONVERSATION_ID -u COPILOT_CLI -u PLUGIN_ROOT -u CLAUDE_CONFIG_DIR -u CODEX_HOME \
    -u GROK_HOOK_EVENT -u CODEXBAR_CONFIG \
    "${extra_env[@]+"${extra_env[@]}"}" HOME="$home" CODEXBAR_QUOTA_FLAG_PATH="$flag_path" "$SCRIPT")
}

# Each case: provider label and extra env assignments (as an array, one
# NAME=value per element) to simulate that tool's own hook runner. Claude
# Code sets neither COPILOT_CLI nor a bare PLUGIN_ROOT, so it's exercised
# as the "no extra env" default case (an empty array). Copilot CLI exports a
# bare PLUGIN_ROOT to plugin hooks as well (it accepts both the
# ${CLAUDE_PLUGIN_ROOT} and ${PLUGIN_ROOT} placeholders), so that case
# carries both variables: COPILOT_CLI must win, or Copilot claims the Codex
# flag.
run_case() {
  local provider="$1"
  shift
  local extra_env=("$@")
  local flag_path="$TMP_DIR/$provider/quota-low.json"
  mkdir -p "$(dirname "$flag_path")"

  # --- no flag file present: must be a silent no-op (exit 0) ---
  local rc=0
  run_reminder "$EMPTY_HOME" "$WORK_DIR" "$flag_path" "${extra_env[@]+"${extra_env[@]}"}" \
    >/dev/null 2>&1 || rc=$?
  [ "$rc" -eq 0 ] || fail "[$provider] expected exit 0 with no flag file, got $rc"

  # --- flag file present: must fire (exit 2), mention window/percent/reset
  #     and the wrap-up procedure, name the cwd dest, then clear the flag ---
  printf '%s' "$FIXTURE" >"$flag_path"

  rc=0
  local stderr_output
  stderr_output="$(run_reminder "$EMPTY_HOME" "$WORK_DIR" "$flag_path" "${extra_env[@]+"${extra_env[@]}"}" \
    2>&1 1>/dev/null)" || rc=$?
  [ "$rc" -eq 2 ] || fail "[$provider] expected exit 2 with a flag file present, got $rc"

  assert_procedure "$stderr_output" "$provider"

  local expected_dest="$WORK_DIR/$TODAY-quota-handoff.md"
  case "$stderr_output" in
    *"$expected_dest"*) ;;
    *) fail "[$provider] reminder does not mention cwd dest $expected_dest (got: $stderr_output)" ;;
  esac
  case "$stderr_output" in
    *"never a temp dir"*) ;;
    *) fail "[$provider] cwd dest should say never a temp dir (got: $stderr_output)" ;;
  esac

  [ ! -f "$flag_path" ] || fail "[$provider] flag file was not cleared after firing"

  # --- a second run with the flag gone must go back to being a no-op ---
  rc=0
  run_reminder "$EMPTY_HOME" "$WORK_DIR" "$flag_path" "${extra_env[@]+"${extra_env[@]}"}" \
    >/dev/null 2>&1 || rc=$?
  [ "$rc" -eq 0 ] || fail "[$provider] expected exit 0 after the flag was already cleared, got $rc"
}

run_case "claude"
run_case "codex" "PLUGIN_ROOT=/tmp/fake-codex-plugin-root"
run_case "copilot" "COPILOT_CLI=1" "PLUGIN_ROOT=/tmp/fake-copilot-plugin-root"

# --- Antigravity CLI: exit 0 with injectSteps JSON on stdout ---
assert_antigravity_json() {
  local stdout_output="$1" label="$2"
  local system_message
  system_message="$(printf '%s' "$stdout_output" | jq -r '.injectSteps[0].systemMessage.systemMessage // empty')" \
    || fail "[$label] stdout is not JSON (got: $stdout_output)"
  [ -n "$system_message" ] || fail "[$label] missing systemMessage (got: $stdout_output)"
  assert_procedure "$system_message" "$label"
}

AGY_FLAG="$TMP_DIR/antigravity/quota-low.json"
mkdir -p "$(dirname "$AGY_FLAG")"

RC=0
AGY_NOFLAG_OUT="$(run_reminder "$EMPTY_HOME" "$WORK_DIR" "$AGY_FLAG" "ANTIGRAVITY_AGENT=1" \
  </dev/null 2>/dev/null)" || RC=$?
[ "$RC" -eq 0 ] || fail "[antigravity] expected exit 0 with no flag file, got $RC"
[ "$AGY_NOFLAG_OUT" = "{}" ] || fail "[antigravity] expected {} with no flag file, got: $AGY_NOFLAG_OUT"

printf '%s' "$FIXTURE" >"$AGY_FLAG"
RC=0
AGY_STDOUT=""
AGY_STDERR=""
AGY_STDOUT="$(run_reminder "$EMPTY_HOME" "$WORK_DIR" "$AGY_FLAG" \
  "ANTIGRAVITY_AGENT=1" </dev/null 2>"$TMP_DIR/agy.stderr")" || RC=$?
AGY_STDERR="$(cat "$TMP_DIR/agy.stderr")"
[ "$RC" -eq 0 ] || fail "[antigravity] expected exit 0 with a flag file present, got $RC"
assert_antigravity_json "$AGY_STDOUT" "antigravity"
case "$AGY_STDERR" in
  *"Then stop"*|*"handoff document"*)
    fail "[antigravity] wrap-up procedure must not go to stderr (got: $AGY_STDERR)"
    ;;
esac
[ ! -f "$AGY_FLAG" ] || fail "[antigravity] flag file was not cleared after firing"

# --- Grok Build loads Claude plugin hooks; it must not claim the Claude flag ---
GROK_FLAG="$TMP_DIR/grok/quota-low.json"
mkdir -p "$(dirname "$GROK_FLAG")"
printf '%s' "$FIXTURE" >"$GROK_FLAG"
RC=0
GROK_OUTPUT="$(run_reminder "$EMPTY_HOME" "$WORK_DIR" "$GROK_FLAG" "GROK_HOOK_EVENT=post_tool_use" 2>&1)" || RC=$?
[ "$RC" -eq 0 ] || fail "[grok] expected exit 0 under Grok Build, got $RC"
[ -z "$GROK_OUTPUT" ] || fail "[grok] expected no reminder under Grok Build (got: $GROK_OUTPUT)"
[ -f "$GROK_FLAG" ] || fail "[grok] Grok Build claimed the Claude flag"

# --- Antigravity pools: remind only when the session's model draws from a
#     pool at or above the rule's threshold; fail open on anything unknown. ---
POOL_BIN="$TMP_DIR/pool-bin"
POOL_USAGE="$TMP_DIR/pool-usage.json"
POOL_CONFIG="$TMP_DIR/pool-config.json"
mkdir -p "$POOL_BIN"
cat >"$POOL_BIN/codexbar" <<STUB
#!/usr/bin/env bash
[ "\$*" = "usage --provider antigravity --json" ] || exit 64
cat "$POOL_USAGE"
STUB
chmod +x "$POOL_BIN/codexbar"
printf '%s' '{"hooks":{"enabled":true,"events":[{"id":"agent-skills-codexbar-quota-handoff-antigravity","threshold":0.9}]}}' >"$POOL_CONFIG"

pool_usage() {
  printf '[{"provider":"antigravity","usage":{"extraRateWindows":[
    {"id":"antigravity-quota-summary-gemini-5h","window":{"usedPercent":%s}},
    {"id":"antigravity-quota-summary-gemini-weekly","window":{"usedPercent":%s}},
    {"id":"antigravity-quota-summary-3p-5h","window":{"usedPercent":%s}},
    {"id":"antigravity-quota-summary-3p-weekly","window":{"usedPercent":%s}}]}}]' "$@" >"$POOL_USAGE"
}

# run_pool_case LABEL MODEL WINDOW FLAG_PERCENT EXPECT(remind|skip) [extra env...]
run_pool_case() {
  local label="$1" model="$2" window="$3" percent="$4" expect="$5"
  shift 5
  local flag="$TMP_DIR/pool/$label.json" rc=0 out
  mkdir -p "$(dirname "$flag")"
  printf '{"event":"quota_low","provider":"antigravity","resetAt":"%s","usagePercent":%s,"window":"%s"}' \
    "$FUTURE_RESET_AT" "$percent" "$window" >"$flag"
  out="$(printf '{"hookEventName":"PreInvocation","modelName":"%s"}' "$model" \
    | run_reminder "$EMPTY_HOME" "$WORK_DIR" "$flag" "ANTIGRAVITY_AGENT=1" \
      "PATH=$POOL_BIN:$PATH" "CODEXBAR_CONFIG=$POOL_CONFIG" "$@" 2>/dev/null)" || rc=$?
  [ "$rc" -eq 0 ] || fail "[pool $label] expected exit 0, got $rc"
  if [ "$expect" = skip ]; then
    [ "$out" = "{}" ] || fail "[pool $label] expected {} when skipped (got: $out)"
    [ -f "$flag" ] || fail "[pool $label] flag for the other pool was claimed"
  else
    [ -n "$(printf '%s' "$out" | jq -r '.injectSteps[0].systemMessage.systemMessage // empty')" ] \
      || fail "[pool $label] expected a reminder (got: $out)"
    [ ! -f "$flag" ] || fail "[pool $label] flag was not cleared after reminding"
  fi
}

# Gemini 5h 1, Gemini weekly 19, Claude/GPT 5h 2, Claude/GPT weekly 92.
pool_usage 1 19 2 92
run_pool_case gemini-weekly gemini-4-neon-medium Weekly 0.92 skip
run_pool_case orchestrator-weekly gemini-pro-orchestrator-neon Weekly 0.92 skip
run_pool_case claude-weekly claude-sonnet-5-5-low Weekly 0.92 remind
run_pool_case gpt-weekly gpt-oss-high weekly 0.92 remind
run_pool_case auto-model auto Weekly 0.92 remind
run_pool_case unknown-window gemini-4-neon-medium Monthly 0.92 remind
# The Session lane reads the 5-hour pools.
pool_usage 95 19 2 92
run_pool_case gemini-session gemini-4-neon-medium Session 0.95 remind
run_pool_case claude-session claude-sonnet-5-5-low Session 0.95 skip
# Both pools over the threshold: the lower one still reminds.
pool_usage 1 91 2 95
run_pool_case both-over gemini-4-neon-medium Weekly 0.95 remind
# No rule threshold: the crossing's own usage is the bar.
printf '{}' >"$POOL_CONFIG"
run_pool_case no-threshold-below gemini-4-neon-medium Weekly 0.95 skip
pool_usage 1 96 2 95
run_pool_case no-threshold-above gemini-4-neon-medium Weekly 0.95 remind
# CodexBar CLI failing or missing pool data fails open.
printf 'not json' >"$POOL_USAGE"
run_pool_case cli-garbage gemini-4-neon-medium Weekly 0.95 remind
printf '#!/usr/bin/env bash\nexit 1\n' >"$POOL_BIN/codexbar"
run_pool_case cli-fails gemini-4-neon-medium Weekly 0.95 remind

# --- multiple Claude accounts (claude-swap): only the session logged in as the
#     flag's account may claim it; CLAUDE_CONFIG_DIR selects the profile. ---
ACCOUNT_HOME="$TMP_DIR/account-home"
ACCOUNT_PROFILE="$TMP_DIR/account-profile"
mkdir -p "$ACCOUNT_HOME" "$ACCOUNT_PROFILE"
printf '{"oauthAccount":{"emailAddress":"work@example.com"}}' >"$ACCOUNT_HOME/.claude.json"
printf '{"oauthAccount":{"emailAddress":"personal@example.com"}}' >"$ACCOUNT_PROFILE/.claude.json"
ACCOUNT_FLAG="$TMP_DIR/account/quota-low.json"
mkdir -p "$(dirname "$ACCOUNT_FLAG")"
printf '%s' "$FIXTURE" | jq -c '.account = "Work@Example.com"' >"$ACCOUNT_FLAG"

RC=0
run_reminder "$ACCOUNT_HOME" "$WORK_DIR" "$ACCOUNT_FLAG" "CLAUDE_CONFIG_DIR=$ACCOUNT_PROFILE" \
  >/dev/null 2>&1 || RC=$?
[ "$RC" -eq 0 ] || fail "[account] other-account session: expected exit 0, got $RC"
[ -f "$ACCOUNT_FLAG" ] || fail "[account] other-account session must leave the flag in place"

RC=0
run_reminder "$ACCOUNT_HOME" "$WORK_DIR" "$ACCOUNT_FLAG" >/dev/null 2>&1 || RC=$?
[ "$RC" -eq 2 ] || fail "[account] matching session (case-insensitive): expected exit 2, got $RC"
[ ! -f "$ACCOUNT_FLAG" ] || fail "[account] matching session did not clear the flag"

# Flag without `account` (Hide personal info): CodexBar polled the default
# profile, so only a session on that profile's account claims it.
printf '%s' "$FIXTURE" >"$ACCOUNT_FLAG"
RC=0
run_reminder "$ACCOUNT_HOME" "$WORK_DIR" "$ACCOUNT_FLAG" "CLAUDE_CONFIG_DIR=$ACCOUNT_PROFILE" \
  >/dev/null 2>&1 || RC=$?
[ "$RC" -eq 0 ] || fail "[account] no-account flag, other profile: expected exit 0, got $RC"
[ -f "$ACCOUNT_FLAG" ] || fail "[account] no-account flag must stay for the default profile"
RC=0
run_reminder "$ACCOUNT_HOME" "$WORK_DIR" "$ACCOUNT_FLAG" >/dev/null 2>&1 || RC=$?
[ "$RC" -eq 2 ] || fail "[account] no-account flag, default profile: expected exit 2, got $RC"

# Default profile's account unknown too: fail open in any session.
printf '%s' "$FIXTURE" >"$ACCOUNT_FLAG"
RC=0
run_reminder "$EMPTY_HOME" "$WORK_DIR" "$ACCOUNT_FLAG" "CLAUDE_CONFIG_DIR=$ACCOUNT_PROFILE" \
  >/dev/null 2>&1 || RC=$?
[ "$RC" -eq 2 ] || fail "[account] no account anywhere: expected exit 2, got $RC"

# Codex: the session's email is a claim in CODEX_HOME/auth.json's ID token,
# either top-level or under the OpenAI profile claim. The payloads below
# encode to unpadded base64url, exercising the padding fix-up.
write_codex_auth() {
  local home="$1" claims="$2" payload
  payload="$(printf '%s' "$claims" | base64 | tr -d '=\n' | tr '+/' '-_')"
  mkdir -p "$home"
  printf '{"tokens":{"id_token":"e30.%s.sig"}}' "$payload" >"$home/auth.json"
}
CODEX_DEFAULT="$ACCOUNT_HOME/.codex"
CODEX_PROFILE="$TMP_DIR/codex-profile"
write_codex_auth "$CODEX_DEFAULT" '{"email":"work@example.com"}'
write_codex_auth "$CODEX_PROFILE" '{"https://api.openai.com/profile":{"email":"personal@example.com"}}'
printf '%s' "$FIXTURE" | jq -c '.provider = "codex" | .account = "personal@example.com"' >"$ACCOUNT_FLAG"

RC=0
run_reminder "$ACCOUNT_HOME" "$WORK_DIR" "$ACCOUNT_FLAG" "PLUGIN_ROOT=/tmp/fake-codex-plugin-root" \
  >/dev/null 2>&1 || RC=$?
[ "$RC" -eq 0 ] || fail "[account] codex other-account session: expected exit 0, got $RC"
[ -f "$ACCOUNT_FLAG" ] || fail "[account] codex other-account session must leave the flag in place"

RC=0
run_reminder "$ACCOUNT_HOME" "$WORK_DIR" "$ACCOUNT_FLAG" "PLUGIN_ROOT=/tmp/fake-codex-plugin-root" \
  "CODEX_HOME=$CODEX_PROFILE" >/dev/null 2>&1 || RC=$?
[ "$RC" -eq 2 ] || fail "[account] codex CODEX_HOME session: expected exit 2, got $RC"
[ ! -f "$ACCOUNT_FLAG" ] || fail "[account] codex CODEX_HOME session did not clear the flag"

printf '%s' "$FIXTURE" | jq -c '.provider = "codex"' >"$ACCOUNT_FLAG"
RC=0
run_reminder "$ACCOUNT_HOME" "$WORK_DIR" "$ACCOUNT_FLAG" "PLUGIN_ROOT=/tmp/fake-codex-plugin-root" \
  "CODEX_HOME=$CODEX_PROFILE" >/dev/null 2>&1 || RC=$?
[ "$RC" -eq 0 ] || fail "[account] codex no-account flag, other home: expected exit 0, got $RC"
RC=0
run_reminder "$ACCOUNT_HOME" "$WORK_DIR" "$ACCOUNT_FLAG" "PLUGIN_ROOT=/tmp/fake-codex-plugin-root" \
  >/dev/null 2>&1 || RC=$?
[ "$RC" -eq 2 ] || fail "[account] codex no-account flag, default home: expected exit 2, got $RC"

# --- agents-memory present, cwd is not a git repo: global short-term path ---
MEM_HOME="$TMP_DIR/mem-home"
mkdir -p "$MEM_HOME/.agents/skills/agents-memory"
printf '# agents-memory\n' >"$MEM_HOME/.agents/skills/agents-memory/SKILL.md"
MEM_FLAG="$TMP_DIR/mem/quota-low.json"
mkdir -p "$(dirname "$MEM_FLAG")"
printf '%s' "$FIXTURE" >"$MEM_FLAG"
RC=0
MEM_STDERR="$(run_reminder "$MEM_HOME" "$WORK_DIR" "$MEM_FLAG" 2>&1 1>/dev/null)" || RC=$?
[ "$RC" -eq 2 ] || fail "agents-memory without git: expected exit 2, got $RC"
assert_procedure "$MEM_STDERR" "agents-memory-global"
GLOBAL_DEST="$MEM_HOME/.agents/memories/$TODAY-handoff-<topic>.md"
case "$MEM_STDERR" in
  *"$GLOBAL_DEST"*) ;;
  *) fail "agents-memory without git: expected dest $GLOBAL_DEST (got: $MEM_STDERR)" ;;
esac
case "$MEM_STDERR" in
  *"never a temp dir"*) fail "agents-memory dest should not say never a temp dir (got: $MEM_STDERR)" ;;
esac
[ ! -d "$MEM_HOME/.agents/memories" ] \
  || fail "hook must not create the global memories directory"

# --- agents-memory present, cwd is a git repo, proj-memory-path.sh works ---
GIT_HOME="$TMP_DIR/git-home"
GIT_WORK="$TMP_DIR/git-work"
mkdir -p "$GIT_HOME/.agents/skills/agents-memory/scripts" "$GIT_WORK"
printf '# agents-memory\n' >"$GIT_HOME/.agents/skills/agents-memory/SKILL.md"
cp "$PROJ_MEMORY_PATH" "$GIT_HOME/.agents/skills/agents-memory/scripts/proj-memory-path.sh"
chmod +x "$GIT_HOME/.agents/skills/agents-memory/scripts/proj-memory-path.sh"
git -C "$GIT_WORK" init -b main >/dev/null
EXPECTED_PROJ_DIR="$(HOME="$GIT_HOME" "$GIT_HOME/.agents/skills/agents-memory/scripts/proj-memory-path.sh" "$GIT_WORK")"
[ ! -d "$EXPECTED_PROJ_DIR" ] || fail "resolver without --ensure should not create $EXPECTED_PROJ_DIR"
GIT_FLAG="$TMP_DIR/git/quota-low.json"
mkdir -p "$(dirname "$GIT_FLAG")"
printf '%s' "$FIXTURE" >"$GIT_FLAG"
RC=0
GIT_STDERR="$(run_reminder "$GIT_HOME" "$GIT_WORK" "$GIT_FLAG" 2>&1 1>/dev/null)" || RC=$?
[ "$RC" -eq 2 ] || fail "agents-memory git: expected exit 2, got $RC"
assert_procedure "$GIT_STDERR" "agents-memory-git"
PROJ_DEST="$EXPECTED_PROJ_DIR/$TODAY-handoff-<topic>.md"
case "$GIT_STDERR" in
  *"$PROJ_DEST"*) ;;
  *) fail "agents-memory git: expected dest $PROJ_DEST (got: $GIT_STDERR)" ;;
esac
[ ! -d "$EXPECTED_PROJ_DIR" ] \
  || fail "hook must not create the project memory directory ($EXPECTED_PROJ_DIR)"

# --- agents-memory present, git repo, but proj-memory-path.sh missing: global ---
NOSCRIPT_HOME="$TMP_DIR/noscript-home"
NOSCRIPT_WORK="$TMP_DIR/noscript-work"
mkdir -p "$NOSCRIPT_HOME/.agents/skills/agents-memory" "$NOSCRIPT_WORK"
printf '# agents-memory\n' >"$NOSCRIPT_HOME/.agents/skills/agents-memory/SKILL.md"
git -C "$NOSCRIPT_WORK" init -b main >/dev/null
NOSCRIPT_FLAG="$TMP_DIR/noscript/quota-low.json"
mkdir -p "$(dirname "$NOSCRIPT_FLAG")"
printf '%s' "$FIXTURE" >"$NOSCRIPT_FLAG"
RC=0
NOSCRIPT_STDERR="$(run_reminder "$NOSCRIPT_HOME" "$NOSCRIPT_WORK" "$NOSCRIPT_FLAG" \
  2>&1 1>/dev/null)" || RC=$?
[ "$RC" -eq 2 ] || fail "agents-memory git without script: expected exit 2, got $RC"
NOSCRIPT_DEST="$NOSCRIPT_HOME/.agents/memories/$TODAY-handoff-<topic>.md"
case "$NOSCRIPT_STDERR" in
  *"$NOSCRIPT_DEST"*) ;;
  *) fail "agents-memory git without script: expected dest $NOSCRIPT_DEST (got: $NOSCRIPT_STDERR)" ;;
esac

# --- agents-memory present, git repo, proj-memory-path.sh exits 1: global ---
FAIL_HOME="$TMP_DIR/fail-home"
FAIL_WORK="$TMP_DIR/fail-work"
mkdir -p "$FAIL_HOME/.agents/skills/agents-memory/scripts" "$FAIL_WORK"
printf '# agents-memory\n' >"$FAIL_HOME/.agents/skills/agents-memory/SKILL.md"
printf '#!/usr/bin/env bash\nexit 1\n' \
  >"$FAIL_HOME/.agents/skills/agents-memory/scripts/proj-memory-path.sh"
chmod +x "$FAIL_HOME/.agents/skills/agents-memory/scripts/proj-memory-path.sh"
git -C "$FAIL_WORK" init -b main >/dev/null
FAIL_FLAG="$TMP_DIR/fail/quota-low.json"
mkdir -p "$(dirname "$FAIL_FLAG")"
printf '%s' "$FIXTURE" >"$FAIL_FLAG"
RC=0
FAIL_STDERR="$(run_reminder "$FAIL_HOME" "$FAIL_WORK" "$FAIL_FLAG" 2>&1 1>/dev/null)" || RC=$?
[ "$RC" -eq 2 ] || fail "agents-memory git with failing script: expected exit 2, got $RC"
FAIL_DEST="$FAIL_HOME/.agents/memories/$TODAY-handoff-<topic>.md"
case "$FAIL_STDERR" in
  *"$FAIL_DEST"*) ;;
  *) fail "agents-memory git with failing script: expected dest $FAIL_DEST (got: $FAIL_STDERR)" ;;
esac

# A relative XDG value is invalid by spec; runtime hooks fall back safely.
FALLBACK_HOME="$TMP_DIR/fallback-home"
mkdir -p "$FALLBACK_HOME/.local/state/codexbar-quota-handoff"
printf '%s' "$FIXTURE" >"$FALLBACK_HOME/.local/state/codexbar-quota-handoff/quota-low-claude.json"
RC=0
(cd "$WORK_DIR" && env -u ANTIGRAVITY_AGENT -u ANTIGRAVITY_CONVERSATION_ID -u COPILOT_CLI -u PLUGIN_ROOT \
  HOME="$FALLBACK_HOME" XDG_STATE_HOME=relative "$SCRIPT" >/dev/null 2>&1) || RC=$?
[ "$RC" -eq 2 ] || fail "relative XDG_STATE_HOME should fall back to HOME, got exit $RC"

# --- concurrent invocations against the same flag (simulating PostToolUse
#     firing for two tool calls in the same parallel batch): the atomic mv
#     claim must guarantee exactly one winner (exit 2, prints once) and one
#     loser (exit 0, silent) — not two duplicate reminders. This holds
#     regardless of scheduling, since only one process's rename of the same
#     source path can ever succeed. ---
CONCURRENT_FLAG="$TMP_DIR/concurrent/quota-low.json"
mkdir -p "$(dirname "$CONCURRENT_FLAG")"
printf '%s' "$FIXTURE" >"$CONCURRENT_FLAG"

RC_A_FILE="$TMP_DIR/rc-a"
RC_B_FILE="$TMP_DIR/rc-b"
(
  rc=0
  run_reminder "$EMPTY_HOME" "$WORK_DIR" "$CONCURRENT_FLAG" >/dev/null 2>&1 || rc=$?
  echo "$rc" >"$RC_A_FILE"
) &
(
  rc=0
  run_reminder "$EMPTY_HOME" "$WORK_DIR" "$CONCURRENT_FLAG" >/dev/null 2>&1 || rc=$?
  echo "$rc" >"$RC_B_FILE"
) &
wait

COMBINED_RCS="$(cat "$RC_A_FILE" "$RC_B_FILE" | sort | paste -sd, -)"
[ "$COMBINED_RCS" = "0,2" ] \
  || fail "expected exactly one concurrent invocation to win (exit 2) and one to lose (exit 0), got: $COMBINED_RCS"

[ ! -f "$CONCURRENT_FLAG" ] || fail "flag file leaked after concurrent invocations"
LEFTOVER_CLAIMS="$(find "$(dirname "$CONCURRENT_FLAG")" -name '*.claimed.*' | wc -l | tr -d ' ')"
[ "$LEFTOVER_CLAIMS" -eq 0 ] || fail "a claimed temp file was left behind after concurrent invocations"

# --- a flag whose resetAt is already in the past (stale, e.g. left unclaimed
#     across a long idle gap) must be discarded silently, not relayed ---
STALE_FLAG="$TMP_DIR/stale/quota-low.json"
mkdir -p "$(dirname "$STALE_FLAG")"
printf '{"event":"quota_low","provider":"claude","resetAt":"%s","timestamp":"2026-08-12T15:32:00Z","usagePercent":1.0,"window":"session"}' \
  "$PAST_RESET_AT" >"$STALE_FLAG"

RC=0
run_reminder "$EMPTY_HOME" "$WORK_DIR" "$STALE_FLAG" >/dev/null 2>&1 || RC=$?
[ "$RC" -eq 0 ] || fail "expected exit 0 for a flag with a past resetAt, got $RC"
[ ! -f "$STALE_FLAG" ] || fail "stale flag file was not cleared"

# --- an unparsable resetAt must fail open (still relay the reminder) ---
UNPARSABLE_FLAG="$TMP_DIR/unparsable/quota-low.json"
mkdir -p "$(dirname "$UNPARSABLE_FLAG")"
printf '{"event":"quota_low","provider":"claude","resetAt":"not-a-date","timestamp":"2026-08-12T15:32:00Z","usagePercent":0.93,"window":"session"}' \
  >"$UNPARSABLE_FLAG"

RC=0
UNPARSABLE_STDERR="$(run_reminder "$EMPTY_HOME" "$WORK_DIR" "$UNPARSABLE_FLAG" \
  2>&1 1>/dev/null)" || RC=$?
[ "$RC" -eq 2 ] || fail "expected exit 2 (fail open) for an unparsable resetAt, got $RC"
assert_procedure "$UNPARSABLE_STDERR" "unparsable"

# --- jq missing from PATH: the flag must be claimed only after jq is
#     confirmed available, so a host whose hook PATH lacks jq doesn't
#     silently consume (and lose) the reminder under `set -e`. A PATH dir
#     with only a bash symlink (no jq) is enough: the jq check must happen
#     before the flag is claimed or any other external tool (date, awk, mv)
#     is invoked. ---
NOJQ_BIN="$TMP_DIR/no-jq-bin"
mkdir -p "$NOJQ_BIN"
for tool in bash mv cat rm awk date printf env; do
  tool_path="$(command -v "$tool" 2>/dev/null || true)"
  [ -n "$tool_path" ] && ln -s "$tool_path" "$NOJQ_BIN/$tool"
done

NOJQ_FLAG="$TMP_DIR/nojq/quota-low.json"
mkdir -p "$(dirname "$NOJQ_FLAG")"
printf '%s' "$FIXTURE" >"$NOJQ_FLAG"

RC=0
NOJQ_STDERR="$(cd "$WORK_DIR" && env -i PATH="$NOJQ_BIN" HOME="$EMPTY_HOME" \
  CODEXBAR_QUOTA_FLAG_PATH="$NOJQ_FLAG" "$SCRIPT" 2>&1 1>/dev/null)" || RC=$?
[ "$RC" -eq 1 ] || fail "missing jq: expected exit 1, got $RC"
[ -f "$NOJQ_FLAG" ] || fail "missing jq: flag file should remain in place, not be consumed"
case "$NOJQ_STDERR" in
  *jq*) ;;
  *) fail "missing jq: stderr should mention jq (got: $NOJQ_STDERR)" ;;
esac

echo "codexbar-quota-handoff quota-reminder checks passed"
