# Reads a transcript window (slurped JSONL objects) and decides whether the
# agent's user-facing text has drifted out of the user's language.
#
# Args: $fmt (claude|codex|copilot|antigravity), $after (id of the last text
# already judged, or ""), $target (the configured reply language zh|ja|ko|en,
# or "" to follow the user's typing), $cached (the typed language cached for
# the session, or ""), $mode (turn|final), $min (minimum CJK characters plus
# Latin words before judging), $thr (CJK share below which text counts as
# Latin-script).
#
# Languages: "zh", "ja", "ko" (told apart by script), "latin" (English or any
# other Latin-script text), and "" for text with too little CJK to decide.
# With a zh/ja/ko target, one message with no CJK and at least five words is
# judged "latin" on its own, whatever $min says.
#
# Output: {user_lang, text_lang, judged, asked, drift, last_id}
#   user_lang  from the last typed user message, null if none in the window
#   text_lang  language of the judged text, null when not judged
#   judged     the selected text was long enough to judge
#   asked      the last typed message names the text's language, as in
#              "reply in English": the user asked for it, so it is no drift
#   drift      judged, not asked, and the text's language is not the target:
#              the configured language, else the user's typed zh/ja/ko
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
# A typed message: "" when it is not mostly CJK (an English message quoting a
# Chinese error), null when it is too short to tell Japanese written in kanji
# from Chinese (the caller then keeps the cached language), else zh/ja/ko.
def user_lang: (.han + .kana + .hangul) as $c
  | if $c == 0 or ($c / ($c + .words)) < $thr then ""
    elif $c < 4 and .kana == 0 and .hangul == 0 then null
    else cjk_lang end;
def text_lang: (.han + .kana + .hangul) as $c
  | if ($c / ($c + .words)) < $thr then "latin" else cjk_lang end;
def strip_injected:
  gsub("<system-reminder>[\\s\\S]*?</system-reminder>"; "")
  | gsub("^\\s+|\\s+$"; "");
# Names a user would write when asking for a reply in that language.
def asks_for($l): test({
    latin: "in English|English (repl|answer|respon)|英文|英語|英语|영어",
    zh: "in Chinese|Chinese (repl|answer|respon)|中文|華語|华语|漢語|汉语|中国語|중국어",
    ja: "in Japanese|Japanese (repl|answer|respon)|日文|日語|日语|日本語|일본어",
    ko: "in Korean|Korean (repl|answer|respon)|韓文|韩文|韓語|韩语|韓国語|한국어"
  }[$l] // "$^"; "i");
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
        # Claude Opus 5.5 and Sonnet 5.5 return the notes between tool calls
        # as progress-update thinking blocks; with the reasoning hidden, a
        # thinking block carries text only when it is such a note.
        ([.message.content[]?
          | if .type == "text" then .text
            elif .type == "thinking" then (.thinking // "")
            else empty end
          | select(type == "string" and length > 0)] | join("\n")) as $t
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
        # Antigravity wraps the typed text in <USER_REQUEST> before metadata.
        ($t | (capture("<USER_REQUEST>(?<r>[\\s\\S]*?)</USER_REQUEST>").r // .)
          | strip_injected | typed) as $u | {k: "u", id: (.step_index | tostring), t: $u}
      else
        select($t | length > 0) | {k: "a", id: (.step_index | tostring), t: $t}
      end
  end;

[ .[] | select(type == "object") ] | [events] as $ev
| ([$ev | to_entries[] | select(.value.k == "u") | .key] | last) as $ui
| (if $ui == null then null else ($ev[$ui].t | strip_code | scripts | user_lang) end) as $user_lang
# The typed message can fall outside a long turn's window; the caller then
# supplies the language it cached for this session.
| (if $target != "" then $target else ($user_lang // $cached) end) as $lang
| (if $lang == "en" then "latin" else $lang end) as $want
| [ $ev | to_entries[] | select(.value.k == "a" and ($ui == null or .key > $ui)) | .value ] as $since_user
| ([ $since_user | to_entries[] | select(.value.id == $after) | .key ] | last) as $ai
| (if $ai == null then $since_user else $since_user[($ai + 1):] end) as $unjudged
| def units: map(.t) | join("\n") | strip_code | scripts | (.han + .kana + .hangul + .words);
  # Each message is judged on its own first. With a CJK target, a message
  # with no CJK at all and a handful of words is drift by itself: notes
  # between tool calls run 5-20 words, below the pooled minimum, and pooled
  # with an earlier CJK message their share still reads as CJK (#438). Mixed
  # text, where the share is what is ambiguous, keeps the pooled minimum.
  ($want | IN("zh", "ja", "ko")) as $cjk_target
| def latin_alone: $cjk_target
    and any(.[]; .t | strip_code | scripts | (.han + .kana + .hangul == 0 and .words >= 5));
  # The final reply is judged alone, so earlier narration in another language
  # cannot condemn it; a final reply too short to judge alone is judged with
  # the turn's text not yet judged.
  (if $mode == "final" then
     ($since_user | if length > 0 then [last] else [] end) as $last
     | if ($last | units) >= $min or ($last | latin_alone) then $last else $unjudged end
   else $unjudged end) as $sel
| ($sel | latin_alone) as $alone
| ($sel | map(.t) | join("\n") | strip_code | scripts) as $s
| ($alone or ($s.han + $s.kana + $s.hangul + $s.words) >= $min) as $judged
| (if $alone then "latin" elif $judged then ($s | text_lang) else null end) as $text_lang
| ($judged and $ui != null and ($ev[$ui].t | asks_for($text_lang))) as $asked
| {
    user_lang: $user_lang,
    text_lang: $text_lang,
    judged: $judged,
    asked: $asked,
    drift: ($judged and ($asked | not) and ($lang | IN("zh", "ja", "ko", "en")) and $text_lang != $want),
    last_id: (if ($sel | length) > 0 then ($sel | last | .id) else null end)
  }
