#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT_DIR/plugins/reply-language-guard/scripts/guard.sh"

fail() {
  echo "reply-language-guard guard check failed: $*" >&2
  exit 1
}

[ -x "$SCRIPT" ] || fail "$SCRIPT is missing or not executable"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT
export REPLY_LANGUAGE_GUARD_STATE_DIR="$TMP_DIR/state"
# Keep the developer's own Claude Code settings and language out of the run.
export CLAUDE_CONFIG_DIR="$TMP_DIR/claude-config"
mkdir -p "$CLAUDE_CONFIG_DIR"
unset REPLY_LANGUAGE_GUARD_LANGUAGE
# Hosts are told apart by environment; start every case from Claude Code.
unset ANTIGRAVITY_AGENT ANTIGRAVITY_CONVERSATION_ID COPILOT_CLI PLUGIN_ROOT GROK_HOOK_EVENT

EN="I have updated the configuration so the build reads the new settings file, then I ran the whole test suite again and every check passed. Next I will look at the remaining warnings in the linter output and fix the ones that come from this change before I report back."
ZH="我已經更新設定，讓 build 讀取新的 settings 檔，接著重新執行整個測試套件，所有檢查都通過了。接下來我會看 linter 輸出裡剩下的警告，先修掉這次修改造成的部分，再向你回報結果。"
ZH_USER="請幫我修好這個 build 的問題"
SHORT_EN="Checking the logs."
CODE_BLOCK=$'```\nThe quick brown fox jumps over the lazy dog again and again while the build runs every single test in the whole repository and prints a very long English log that should never count as prose.\n```'

claude_user() { jq -nc --arg t "$1" --arg id "$2" '{type:"user",uuid:$id,message:{role:"user",content:$t}}'; }
claude_meta() { jq -nc --arg t "$1" '{type:"user",isMeta:true,uuid:"meta",message:{role:"user",content:$t}}'; }
claude_text() { jq -nc --arg t "$1" --arg id "$2" '{type:"assistant",uuid:$id,message:{role:"assistant",content:[{type:"text",text:$t}]}}'; }
claude_note() { jq -nc --arg t "$1" --arg id "$2" '{type:"assistant",uuid:$id,message:{role:"assistant",content:[{type:"thinking",thinking:$t,signature:"x"}]}}'; }
claude_tool() { jq -nc --arg id "$1" '{type:"assistant",uuid:$id,message:{role:"assistant",content:[{type:"tool_use",id:$id,name:"Bash",input:{}}]}}'; }
claude_result() { jq -nc '{type:"user",uuid:"r",message:{role:"user",content:[{type:"tool_result",tool_use_id:"x",content:"ok"}]}}'; }

# run_guard <mode> <transcript> [extra jq payload fields as JSON object]
# Sets STATUS, OUT, ERR.
run_guard() {
  local mode="$1" transcript="$2" extra="${3:-}"
  # Not "${3:-{\}}": Bash 3.2 keeps the backslash and jq rejects the JSON.
  [ -n "$extra" ] || extra='{}'
  local payload
  payload="$(jq -nc --arg t "$transcript" --argjson e "$extra" \
    '{session_id:"s",transcript_path:$t} + $e')"
  set +e
  OUT="$(printf '%s' "$payload" | "$SCRIPT" "$mode" 2>"$TMP_DIR/err")"
  STATUS=$?
  set -e
  ERR="$(cat "$TMP_DIR/err")"
}
reset_state() { rm -rf "$REPLY_LANGUAGE_GUARD_STATE_DIR"; }

T="$TMP_DIR/t.jsonl"

JA="設定を更新して、ビルドが新しい設定ファイルを読み込むようにしました。その後、テストスイート全体をもう一度実行し、すべてのチェックが通りました。次に、リンターの出力に残っている警告を確認し、今回の変更が原因のものを修正してから報告します。"
KO="빌드가 새 설정 파일을 읽도록 구성을 업데이트한 다음 전체 테스트 스위트를 다시 실행했고 모든 검사를 통과했습니다. 다음으로 린터 출력에 남은 경고를 살펴보고 이번 변경으로 생긴 경고를 고친 뒤 결과를 보고하겠습니다."
JA_USER="このビルドの問題を直してください"
KO_USER="이 빌드 문제를 고쳐 주세요"

# Chinese user, English narration between tool calls: remind mid-turn.
reset_state
{ claude_user "$ZH_USER" u1; claude_text "$EN" a1; claude_tool t1; claude_result; } > "$T"
run_guard turn "$T"
[ "$STATUS" -eq 2 ] || fail "English narration after a Chinese prompt did not exit 2 (got $STATUS)"
case "$ERR" in *"in English, but the user writes in Chinese"*) ;; *) fail "reminder does not name both languages: $ERR" ;; esac

# Nothing new since the last check: stay quiet.
run_guard turn "$T"
[ "$STATUS" -eq 0 ] || fail "re-judged text it had already reminded about"

# New English inside the cooldown: stay quiet.
claude_text "$EN" a2 >> "$T"
run_guard turn "$T"
[ "$STATUS" -eq 0 ] || fail "reminded again inside the cooldown"

# Cooldown passed and new English: remind again.
for i in 1 2 3; do claude_tool "c$i" >> "$T"; run_guard turn "$T"; done
claude_text "$EN" a3 >> "$T"
run_guard turn "$T"
[ "$STATUS" -eq 2 ] || fail "did not remind again after the cooldown (got $STATUS)"

# Chinese narration: quiet.
reset_state
{ claude_user "$ZH_USER" u1; claude_text "$ZH" a1; } > "$T"
run_guard turn "$T"
[ "$STATUS" -eq 0 ] || fail "Chinese narration was flagged"

# Chinese with a long English code block: code does not count.
reset_state
{ claude_user "$ZH_USER" u1; claude_text "$ZH"$'\n'"$CODE_BLOCK" a1; } > "$T"
run_guard turn "$T"
[ "$STATUS" -eq 0 ] || fail "an English code block counted as prose"

# Drift from one CJK language to another counts too.
# expect_lang <user text> <agent text> <expected status> <label>
expect_lang() {
  reset_state
  { claude_user "$1" u1; claude_text "$2" a1; } > "$T"
  run_guard turn "$T"
  [ "$STATUS" -eq "$3" ] || fail "$4 (got $STATUS: $ERR)"
}
expect_lang "$ZH_USER" "$JA" 2 "Japanese reply to a Chinese prompt was not flagged"
case "$ERR" in *"in Japanese, but the user writes in Chinese"*) ;; *) fail "Japanese drift misnamed: $ERR" ;; esac
expect_lang "$ZH_USER" "$KO" 2 "Korean reply to a Chinese prompt was not flagged"
expect_lang "$JA_USER" "$JA" 0 "Japanese reply to a Japanese prompt was flagged"
expect_lang "$JA_USER" "$ZH" 2 "Chinese reply to a Japanese prompt was not flagged"
expect_lang "$JA_USER" "$EN" 2 "English reply to a Japanese prompt was not flagged"
expect_lang "$KO_USER" "$KO" 0 "Korean reply to a Korean prompt was flagged"
expect_lang "$KO_USER" "$JA" 2 "Japanese reply to a Korean prompt was not flagged"

# A request for another language in the user's own message is honoured.
expect_lang "請用英文回覆我，說明這個建置問題" "$EN" 0 "English reply the user asked for was flagged"
expect_lang "このビルドの問題を英語で説明してください" "$EN" 0 "English reply asked for in Japanese was flagged"
expect_lang "$ZH_USER" "$JA" 2 "asking for nothing still let Japanese through"

# A configured reply language wins over the language the user types.
printf '{"language":"zh-TW"}\n' > "$CLAUDE_CONFIG_DIR/settings.json"
expect_lang "please fix this build issue for me" "$EN" 2 "English reply under a zh-TW setting was not flagged"
case "$ERR" in *"reply language is set to Chinese"*) ;; *) fail "configured reminder misworded: $ERR" ;; esac
expect_lang "please fix this build issue for me" "$ZH" 0 "Chinese reply under a zh-TW setting was flagged"
expect_lang "please answer in English this time" "$EN" 0 "explicit English request under a zh-TW setting was flagged"
# The project's settings outrank the user's.
PROJ="$TMP_DIR/proj"
mkdir -p "$PROJ/.claude"
printf '{"language":"日本語"}\n' > "$PROJ/.claude/settings.json"
reset_state
{ claude_user "$ZH_USER" u1; claude_text "$ZH" a1; } > "$T"
run_guard turn "$T" "$(jq -nc --arg c "$PROJ" '{cwd:$c}')"
[ "$STATUS" -eq 2 ] || fail "project language setting was ignored (got $STATUS)"
# The environment outranks every settings file; a language it cannot map
# falls back to following the user's typing.
REPLY_LANGUAGE_GUARD_LANGUAGE=English expect_lang "$ZH_USER" "$EN" 0 "env English setting still flagged English"
REPLY_LANGUAGE_GUARD_LANGUAGE=Deutsch expect_lang "$ZH_USER" "$EN" 2 "unmapped language did not fall back to the user's typing"
rm -f "$CLAUDE_CONFIG_DIR/settings.json"

# An English message quoting Chinese is an English message.
expect_lang "Why does the build log say 找不到檔案 when the file is right there?" "$EN" 0 "English user quoting Chinese was taken for Chinese"
# Two kanji are too few to tell Japanese from Chinese: the cached language holds.
reset_state
{ claude_user "$JA_USER" u1; claude_text "$JA" a1; } > "$T"
run_guard turn "$T"
{ claude_user "続行" u2; claude_text "$JA" a2; } >> "$T"
run_guard turn "$T"
[ "$STATUS" -eq 0 ] || fail "a two-kanji reply turned a Japanese user Chinese (got $STATUS)"

# Progress notes arrive as thinking blocks on newer Claude models; an empty
# thinking block (hidden reasoning) is not text.
reset_state
{ claude_user "$ZH_USER" u1; claude_note "$EN" n1; claude_tool t1; claude_result; } > "$T"
run_guard turn "$T"
[ "$STATUS" -eq 2 ] || fail "English progress note in a thinking block was not flagged (got $STATUS)"
reset_state
{ claude_user "$ZH_USER" u1; claude_note "$ZH" n1; claude_tool t1; claude_result; } > "$T"
run_guard turn "$T"
[ "$STATUS" -eq 0 ] || fail "Chinese progress note in a thinking block was flagged (got $STATUS)"
reset_state
{ claude_user "$ZH_USER" u1; claude_note "" n1; claude_text "$ZH" a1; } > "$T"
run_guard final "$T"
[ "$STATUS" -eq 0 ] || fail "an empty thinking block changed the verdict (got $STATUS)"

# A half-written last line costs only itself.
reset_state
{ claude_user "$ZH_USER" u1; claude_text "$EN" a1; printf '{"type":"assistant","uuid":'; } > "$T"
run_guard turn "$T"
[ "$STATUS" -eq 2 ] || fail "a truncated last line hid the drift (got $STATUS)"

# A failed tool call fires PostToolUseFailure, whose payload adds an error.
reset_state
{ claude_user "$ZH_USER" u1; claude_text "$EN" a1; claude_tool t1; } > "$T"
run_guard turn "$T" '{"hook_event_name":"PostToolUseFailure","tool_name":"Bash","error":"exit 1"}'
[ "$STATUS" -eq 2 ] || fail "English narration before a failed tool call was not flagged (got $STATUS)"

# Parallel tool calls remind once, not once each.
reset_state
{ claude_user "$ZH_USER" u1; claude_text "$EN" a1; } > "$T"
PAYLOAD="$(jq -nc --arg t "$T" '{session_id:"s",transcript_path:$t}')"
for i in 1 2 3 4; do
  (rc=0; printf '%s' "$PAYLOAD" | "$SCRIPT" turn 2>/dev/null || rc=$?; echo "$rc" > "$TMP_DIR/par$i") &
done
wait
REMINDED=0
for i in 1 2 3 4; do [ "$(cat "$TMP_DIR/par$i")" = 2 ] && REMINDED=$((REMINDED + 1)); done
[ "$REMINDED" -eq 1 ] || fail "parallel checks reminded $REMINDED times, not once"

# A held lock is honoured even where `mkdir` reports success for a directory
# that already exists: uutils coreutils 0.10.0, Ubuntu 26.04's default, does
# so without -p (fixed upstream in https://github.com/uutils/coreutils/pull/13986).
# The shim emulates it; the lock is the one a concurrent check would hold.
SHIM="$TMP_DIR/shim"
mkdir -p "$SHIM"
printf '#!/usr/bin/env bash\n"%s" "$@" 2>/dev/null\nexit 0\n' "$(command -v mkdir)" > "$SHIM/mkdir"
chmod +x "$SHIM/mkdir"
reset_state
mkdir -m 700 "$REPLY_LANGUAGE_GUARD_STATE_DIR"
: > "$REPLY_LANGUAGE_GUARD_STATE_DIR/s.state.lock"
{ claude_user "$ZH_USER" u1; claude_text "$EN" a1; } > "$T"
PATH="$SHIM:$PATH" run_guard turn "$T"
[ "$STATUS" -eq 0 ] || fail "a check ran while another held the lock (got $STATUS)"

# A Chinese note cannot carry the short English notes after it (#438): with a
# CJK target, a note with no CJK and at least five words is drift on its own.
reset_state
{ claude_user "請幫我修這個測試，然後回報結果" u1
  claude_note "已完成第一步，二十二個測試全數通過。接著把模擬服務接進開發腳本，然後檢查個資。" a1; } > "$T"
run_guard turn "$T"
[ "$STATUS" -eq 0 ] || fail "a short Chinese note was flagged (got $STATUS)"
claude_note "Now wiring it into the dev script:" a2 >> "$T"
run_guard turn "$T"
[ "$STATUS" -eq 2 ] || fail "a short English note after a Chinese one was not flagged (got $STATUS)"
# The same under a configured zh-TW language, with an English-typed prompt.
reset_state
{ claude_user "fix the flaky test please" u1; claude_text "Next, the CI and docs:" a1; } > "$T"
REPLY_LANGUAGE_GUARD_LANGUAGE=zh-TW run_guard turn "$T"
[ "$STATUS" -eq 2 ] || fail "a five-word English note under zh-TW was not flagged (got $STATUS)"
# Mixed text still waits for the pooled minimum.
reset_state
{ claude_user "$ZH_USER" u1; claude_text "接著跑 the full test suite on the VM" a1; } > "$T"
run_guard turn "$T"
[ "$STATUS" -eq 0 ] || fail "a short mixed note was judged on its own (got $STATUS)"
# The rule is for CJK targets only: an English user's short notes stay quiet.
reset_state
{ claude_user "Please fix the build" u1; claude_text "Now wiring it into the dev script:" a1; } > "$T"
run_guard turn "$T"
[ "$STATUS" -eq 0 ] || fail "a short English note to an English user was flagged (got $STATUS)"
# The final reply is judged alone by the same rule.
reset_state
{ claude_user "$ZH_USER" u1; claude_text "$ZH" a1; claude_tool t1; claude_result
  claude_text "All tests pass and the branch is pushed." a2; } > "$T"
run_guard turn "$T"
run_guard final "$T"
[ "$STATUS" -eq 2 ] || fail "a short English final reply after Chinese text passed (got $STATUS)"

# English user: English replies are correct.
reset_state
{ claude_user "Please fix the build" u1; claude_text "$EN" a1; } > "$T"
run_guard turn "$T"
[ "$STATUS" -eq 0 ] || fail "English reply to an English prompt was flagged"

# Too short to judge, then judged once enough text accumulates.
reset_state
{ claude_user "$ZH_USER" u1; claude_text "$SHORT_EN" a1; } > "$T"
run_guard turn "$T"
[ "$STATUS" -eq 0 ] || fail "a single short line was judged"
claude_text "$EN" a2 >> "$T"
run_guard turn "$T"
[ "$STATUS" -eq 2 ] || fail "accumulated English narration was not judged (got $STATUS)"

# Injected messages after the typed prompt do not change the user's language.
reset_state
{ claude_user "$ZH_USER" u1; claude_meta "Base directory for this skill: follow these English instructions"
  claude_user "<task-notification>A background task finished in English</task-notification>" n1
  claude_user "<system-reminder>English reminder</system-reminder>" n2
  claude_text "$EN" a1; } > "$T"
run_guard turn "$T"
[ "$STATUS" -eq 2 ] || fail "injected English messages masked the Chinese prompt (got $STATUS)"

# Final reply in English: ask for a rewrite, once.
reset_state
{ claude_user "$ZH_USER" u1; claude_text "$ZH" a1; claude_tool t1; claude_result; claude_text "$EN" a2; } > "$T"
run_guard final "$T"
[ "$STATUS" -eq 2 ] || fail "English final reply was not blocked (got $STATUS)"
case "$ERR" in *"Rewrite"*) ;; *) fail "final reminder does not ask for a rewrite: $ERR" ;; esac
run_guard final "$T" '{"stop_hook_active":true}'
[ "$STATUS" -eq 0 ] || fail "Stop blocked again while stop_hook_active"
# A host that omits stop_hook_active still gets one request per reply.
run_guard final "$T"
[ "$STATUS" -eq 0 ] || fail "Stop asked twice for the same reply (got $STATUS)"

# A final reply too short to judge alone is judged with the turn's unjudged text.
# Each about 25 words: under the 40-unit minimum alone, over it together.
SHORT_EN="Done: all four files share one template, so the timeout metrics fix belongs in a single shared module instead of four separate copies of it."
SHORT_EN2="I will read the four text files one at a time now, with a separate call for each, then summarise what they have in common."
reset_state
{ claude_user "$ZH_USER" u1; claude_text "$SHORT_EN2" a1; claude_tool t1; claude_result; claude_text "$SHORT_EN" a2; } > "$T"
run_guard final "$T"
[ "$STATUS" -eq 2 ] || fail "short English narration plus short English final reply passed (got $STATUS)"

# Final reply in Chinese after English narration: only the final reply counts.
reset_state
{ claude_user "$ZH_USER" u1; claude_text "$EN" a1; claude_tool t1; claude_result; claude_text "$ZH" a2; } > "$T"
run_guard final "$T"
[ "$STATUS" -eq 0 ] || fail "Chinese final reply was blocked for earlier narration"

# Subagent hooks are ignored.
reset_state
{ claude_user "$ZH_USER" u1; claude_text "$EN" a1; } > "$T"
run_guard turn "$T" '{"agent_id":"sub-1"}'
[ "$STATUS" -eq 0 ] || fail "a subagent's text was judged"

# The typed prompt fell out of the tail window: reuse the cached verdict.
reset_state
{ claude_user "$ZH_USER" u1; claude_text "$ZH" a1; } > "$T"
run_guard turn "$T"
for i in $(seq 1 10); do claude_tool "w$i" >> "$T"; done
claude_text "$EN" a2 >> "$T"
REPLY_LANGUAGE_GUARD_WINDOW=3 run_guard turn "$T"
[ "$STATUS" -eq 2 ] || fail "cached user language was not used outside the window (got $STATUS)"

# CRLF transcript (Windows checkouts and tools).
reset_state
{ claude_user "$ZH_USER" u1; claude_text "$EN" a1; } | sed 's/$/\r/' > "$T"
run_guard turn "$T"
[ "$STATUS" -eq 2 ] || fail "CRLF transcript was not parsed (got $STATUS)"

# A state directory someone planted as a symlink is refused, failing open.
reset_state
mkdir -p "$TMP_DIR/elsewhere"
ln -s "$TMP_DIR/elsewhere" "$REPLY_LANGUAGE_GUARD_STATE_DIR"
{ claude_user "$ZH_USER" u1; claude_text "$EN" a1; } > "$T"
# Git Bash's ln -s copies unless native symlinks are enabled: check only a
# real link.
if [ -L "$REPLY_LANGUAGE_GUARD_STATE_DIR" ]; then
  run_guard turn "$T"
  [ "$STATUS" -eq 0 ] || fail "a symlinked state directory was used (got $STATUS)"
  [ -z "$(ls -A "$TMP_DIR/elsewhere")" ] || fail "state was written through a symlinked directory"
fi
rm -rf "$REPLY_LANGUAGE_GUARD_STATE_DIR"

# The state directory is private (Git Bash maps no POSIX modes onto NTFS).
reset_state
run_guard turn "$T"
case "$(uname -s)" in
  MINGW* | MSYS* | CYGWIN*) ;;
  *)
    case "$(ls -ld "$REPLY_LANGUAGE_GUARD_STATE_DIR")" in
      drwx------*) ;;
      *) fail "state directory is not mode 700: $(ls -ld "$REPLY_LANGUAGE_GUARD_STATE_DIR")" ;;
    esac
    ;;
esac

# Missing transcript, Grok, and a missing jq all fail open.
reset_state
run_guard turn "$TMP_DIR/missing.jsonl"
[ "$STATUS" -eq 0 ] || fail "missing transcript did not fail open"
{ claude_user "$ZH_USER" u1; claude_text "$EN" a1; } > "$T"
GROK_HOOK_EVENT=PostToolUse run_guard turn "$T"
[ "$STATUS" -eq 0 ] || fail "Grok Build was not skipped"
# Drop every PATH entry that holds jq rather than linking tools into a fresh
# directory: Git Bash's programs need the DLLs beside them on Windows.
NOJQ_PATH=""
IFS=':' read -r -a path_dirs <<< "$PATH"
for dir in "${path_dirs[@]}"; do
  [ -n "$dir" ] || continue
  [ -e "$dir/jq" ] || [ -e "$dir/jq.exe" ] || NOJQ_PATH="${NOJQ_PATH:+$NOJQ_PATH:}$dir"
done
BASH_BIN="$(command -v bash)"
set +e
OUT="$(printf '{}' | PATH="$NOJQ_PATH" ANTIGRAVITY_AGENT=1 "$BASH_BIN" "$SCRIPT" turn)"
STATUS=$?
set -e
[ "$STATUS" -eq 0 ] && [ "$OUT" = "{}" ] || fail "missing jq did not fail open with {} (status $STATUS, out $OUT)"

# Antigravity: inject a system message on stdout, exit 0.
reset_state
# Antigravity wraps typed text as <USER_REQUEST>...</USER_REQUEST> plus metadata.
{ jq -nc --arg t "<USER_REQUEST>
$ZH_USER
</USER_REQUEST>
<ADDITIONAL_METADATA>
The current local time is 2026-01-01T00:00:00Z.
</ADDITIONAL_METADATA>" '{type:"USER_INPUT",source:"USER_EXPLICIT",step_index:0,content:$t}'
  jq -nc --arg t "$EN" '{type:"PLANNER_RESPONSE",source:"MODEL",step_index:1,content:$t}'; } > "$T"
set +e
OUT="$(jq -nc --arg t "$T" '{conversationId:"c",transcriptPath:$t,invocationNum:1}' \
  | ANTIGRAVITY_AGENT=1 "$SCRIPT" turn)"
STATUS=$?
set -e
[ "$STATUS" -eq 0 ] || fail "Antigravity hook did not exit 0"
printf '%s' "$OUT" | jq -e '.injectSteps[0].systemMessage.systemMessage | test("user.s language")' >/dev/null \
  || fail "Antigravity hook did not inject the reminder: $OUT"
reset_state
{ jq -nc --arg t "$ZH_USER" '{type:"USER_INPUT",source:"USER_EXPLICIT",step_index:0,content:$t}'
  jq -nc --arg t "$ZH" '{type:"PLANNER_RESPONSE",source:"MODEL",step_index:1,content:$t}'; } > "$T"
OUT="$(jq -nc --arg t "$T" '{conversationId:"c",transcriptPath:$t}' | ANTIGRAVITY_AGENT=1 "$SCRIPT" turn)"
[ "$OUT" = "{}" ] || fail "Antigravity hook printed more than {} without drift: $OUT"

# Antigravity Stop (final): continue with reason on drift, honour continuationActive, {} without drift.
reset_state
{ jq -nc --arg t "$ZH_USER" '{type:"USER_INPUT",source:"USER_EXPLICIT",step_index:0,content:$t}'
  jq -nc --arg t "$EN" '{type:"PLANNER_RESPONSE",source:"MODEL",step_index:1,content:$t}'; } > "$T"
set +e
OUT="$(jq -nc --arg t "$T" '{conversationId:"c",transcriptPath:$t,continuationActive:false}' \
  | ANTIGRAVITY_AGENT=1 "$SCRIPT" final)"
STATUS=$?
set -e
[ "$STATUS" -eq 0 ] || fail "Antigravity Stop hook did not exit 0"
printf '%s' "$OUT" | jq -e '.decision == "continue" and (.reason | test("user.s language"))' >/dev/null \
  || fail "Antigravity Stop hook did not request continue with reason: $OUT"
OUT="$(jq -nc --arg t "$T" '{conversationId:"c",transcriptPath:$t,continuationActive:true}' \
  | ANTIGRAVITY_AGENT=1 "$SCRIPT" final)"
[ "$OUT" = "{}" ] || fail "Antigravity Stop hook did not honour continuationActive: $OUT"
reset_state
{ jq -nc --arg t "$ZH_USER" '{type:"USER_INPUT",source:"USER_EXPLICIT",step_index:0,content:$t}'
  jq -nc --arg t "$ZH" '{type:"PLANNER_RESPONSE",source:"MODEL",step_index:1,content:$t}'; } > "$T"
OUT="$(jq -nc --arg t "$T" '{conversationId:"c",transcriptPath:$t}' | ANTIGRAVITY_AGENT=1 "$SCRIPT" final)"
[ "$OUT" = "{}" ] || fail "Antigravity Stop hook printed more than {} without drift: $OUT"

# Codex rollout format.
reset_state
{ jq -nc '{type:"response_item",timestamp:"t0",payload:{type:"message",role:"user",content:[{type:"input_text",text:"<environment_context>cwd</environment_context>"}]}}'
  jq -nc --arg t "$ZH_USER" '{type:"response_item",timestamp:"t1",payload:{type:"message",role:"user",content:[{type:"input_text",text:$t}]}}'
  jq -nc --arg t "$EN" '{type:"response_item",timestamp:"t2",payload:{type:"message",role:"assistant",content:[{type:"output_text",text:$t}]}}'; } > "$T"
PLUGIN_ROOT=/plugin run_guard turn "$T"
[ "$STATUS" -eq 2 ] || fail "Codex drift was not detected (got $STATUS)"

# Copilot CLI events format.
reset_state
{ jq -nc --arg t "$ZH_USER" '{type:"user.message",id:"e1",data:{content:$t}}'
  jq -nc --arg t "$EN" '{type:"assistant.message",id:"e2",data:{content:$t}}'; } > "$T"
COPILOT_CLI=1 PLUGIN_ROOT=/plugin run_guard turn "$T"
[ "$STATUS" -eq 2 ] || fail "Copilot drift was not detected (got $STATUS)"

echo "reply-language-guard guard checks passed"
