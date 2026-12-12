# Reads a transcript window (slurped JSONL objects) and decides whether the
# agent's user-facing text has drifted out of the user's language.
#
# Args: $fmt (claude|codex|copilot|antigravity), $after (id of the last text
# already judged, or ""), $cached (the user language cached for the session,
# or ""), $mode (turn|final), $min (minimum CJK characters plus Latin words
# before judging), $thr (CJK share below which text counts as Latin-script).
#
# Languages: "zh", "ja", "ko" (told apart by script), "latin" (English or any
# other Latin-script text), and "" for text with too little CJK to decide.
#
# Output: {user_lang, text_lang, judged, drift, last_id}
#   user_lang  from the last typed user message, null if none in the window
#   text_lang  language of the judged text, null when not judged
#   judged     the selected text was long enough to judge
#   drift      judged, the user writes zh/ja/ko, and the text's language differs
#   last_id    id of the newest text considered, for the caller's state

def strip_code:
  gsub("```[\\s\\S]*?```"; " ")
  | gsub("`[^`\\n]*`"; " ")
  | gsub("https?://\\S+"; " ");
def count(re): [match(re; "g")] | length;
def word_count: count("[A-Za-z][A-Za-z'-]*");
# Script counts of already code-stripped text.
def scripts: {
  han: count("\\p{Han}"),
  kana: count("[\\p{Hiragana}\\p{Katakana}]"),
  hangul: count("\\p{Hangul}"),
  words: word_count
};
# Hangul marks Korean; kana marks Japanese, since Chinese text carries none
# and Japanese text runs well above 15% kana among its CJK characters.
def cjk_lang: if .hangul * 2 >= (.han + .kana + .hangul) then "ko"
  elif .kana >= 0.15 * (.han + .kana) then "ja"
  else "zh" end;
def user_lang: scripts | if (.han + .kana + .hangul) < 2 then "" else cjk_lang end;
def text_lang: (.han + .kana + .hangul) as $c
  | if ($c / ($c + .words)) < $thr then "latin" else cjk_lang end;
def strip_injected:
  gsub("<system-reminder>[\\s\\S]*?</system-reminder>"; "")
  | gsub("^\\s+|\\s+$"; "");
# A typed message: injected context, notifications, and expanded slash
# commands all start with a tag or a generated heading.
def typed: select(length > 0 and (startswith("<") | not) and (startswith("# AGENTS.md") | not));

# Normalise every format to {k: "u"|"a", id, t}.
def events:
  if $fmt == "claude" then
    .[] | select(.type == "user" or .type == "assistant") | select(.isMeta != true)
    | if .type == "user" then
        (.message.content
          | if type == "string" then .
            elif type == "array" then ([.[] | select(.type == "text") | .text] | join("\n"))
            else "" end
          | strip_injected | typed) as $t
        | {k: "u", id: .uuid, t: $t}
      else
        ([.message.content[]? | select(.type == "text") | .text] | join("\n")) as $t
        | select($t | length > 0)
        | {k: "a", id: .uuid, t: $t}
      end
  elif $fmt == "codex" then
    .[] | select(.type == "response_item" and .payload.type == "message")
    | if .payload.role == "user" then
        ([.payload.content[]? | select(.type == "input_text") | .text] | join("\n")
          | strip_injected | typed) as $t
        | {k: "u", id: .timestamp, t: $t}
      elif .payload.role == "assistant" then
        ([.payload.content[]? | select(.type == "output_text") | .text] | join("\n")) as $t
        | select($t | length > 0)
        | {k: "a", id: .timestamp, t: $t}
      else empty end
  elif $fmt == "copilot" then
    .[] | select(.type == "user.message" or .type == "assistant.message")
    | (.data.content // "") as $t
    | if .type == "user.message" then
        ($t | strip_injected | typed) as $u | {k: "u", id: (.id // .timestamp), t: $u}
      else
        select($t | length > 0) | {k: "a", id: (.id // .timestamp), t: $t}
      end
  else
    .[] | select(.type == "USER_INPUT" or .type == "PLANNER_RESPONSE")
    | (.content // "") as $t
    | select($t | type == "string")
    | if .type == "USER_INPUT" then
        ($t | strip_injected | typed) as $u | {k: "u", id: (.step_index | tostring), t: $u}
      else
        select($t | length > 0) | {k: "a", id: (.step_index | tostring), t: $t}
      end
  end;

[ .[] | select(type == "object") ] | [events] as $ev
| ([$ev | to_entries[] | select(.value.k == "u") | .key] | last) as $ui
| (if $ui == null then null else ($ev[$ui].t | strip_code | user_lang) end) as $user_lang
# The typed message can fall outside a long turn's window; the caller then
# supplies the language it cached for this session.
| ($user_lang // $cached) as $lang
| [ $ev | to_entries[] | select(.value.k == "a" and ($ui == null or .key > $ui)) | .value ] as $since_user
| ([ $since_user | to_entries[] | select(.value.id == $after) | .key ] | last) as $ai
| (if $mode == "final" then ($since_user | if length > 0 then [last] else [] end)
   elif $ai == null then $since_user
   else $since_user[($ai + 1):] end) as $sel
| ($sel | map(.t) | join("\n") | strip_code | scripts) as $s
| (($s.han + $s.kana + $s.hangul + $s.words) >= $min) as $judged
| (if $judged then ($s | text_lang) else null end) as $text_lang
| {
    user_lang: $user_lang,
    text_lang: $text_lang,
    judged: $judged,
    drift: ($judged and ($lang | IN("zh", "ja", "ko")) and $text_lang != $lang),
    last_id: (if ($sel | length) > 0 then ($sel | last | .id) else null end)
  }
