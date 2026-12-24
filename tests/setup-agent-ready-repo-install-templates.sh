#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT_DIR/skills/setup-agent-ready-repo/scripts/install-templates.sh"

fail() {
  echo "setup-agent-ready-repo-install-templates test failed: $*" >&2
  exit 1
}

[ -x "$SCRIPT" ] || fail "$SCRIPT is missing or not executable"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

# --- GitHub installs the pull-request document, never the merge-request one ---
GH_DIR="$TMP_DIR/gh"
mkdir -p "$GH_DIR"
"$SCRIPT" --forge github "$GH_DIR" >/dev/null
for f in issue-tracker.md pull-request.md verification.md; do
  [ -f "$GH_DIR/docs/agents/$f" ] || fail "github install did not write $f"
done
[ ! -f "$GH_DIR/docs/agents/merge-request.md" ] \
  || fail "github install wrote merge-request.md"

# The copy is byte-identical to the template: that is the whole point of
# copying rather than regenerating.
cmp -s "$ROOT_DIR/skills/setup-agent-ready-repo/assets/templates/pull-request.md" \
       "$GH_DIR/docs/agents/pull-request.md" \
  || fail "installed pull-request.md is not a byte copy of its template"

# --- re-running never clobbers an edited document ---
echo "edited by the agent" >> "$GH_DIR/docs/agents/verification.md"
BEFORE="$(cksum < "$GH_DIR/docs/agents/verification.md")"
"$SCRIPT" --forge github "$GH_DIR" >/dev/null
[ "$BEFORE" = "$(cksum < "$GH_DIR/docs/agents/verification.md")" ] \
  || fail "re-running overwrote an existing document"

# --force is the way to overwrite
"$SCRIPT" --forge github --force "$GH_DIR" >/dev/null
[ "$BEFORE" != "$(cksum < "$GH_DIR/docs/agents/verification.md")" ] \
  || fail "--force did not overwrite"

# --- GitLab names the same template merge-request.md ---
GL_DIR="$TMP_DIR/gl"
mkdir -p "$GL_DIR"
"$SCRIPT" --forge gitlab "$GL_DIR" >/dev/null
[ -f "$GL_DIR/docs/agents/merge-request.md" ] || fail "gitlab install did not write merge-request.md"
[ ! -f "$GL_DIR/docs/agents/pull-request.md" ] || fail "gitlab install wrote pull-request.md"

# --- no remote installs verification.md alone ---
NONE_DIR="$TMP_DIR/none"
mkdir -p "$NONE_DIR"
"$SCRIPT" --forge none "$NONE_DIR" >/dev/null
[ -f "$NONE_DIR/docs/agents/verification.md" ] || fail "none install did not write verification.md"
[ ! -f "$NONE_DIR/docs/agents/issue-tracker.md" ] || fail "none install wrote a ticket document"

# --- check catches an unresolved placeholder in a fresh copy ---
if "$SCRIPT" --check "$GL_DIR" >/dev/null 2>&1; then
  fail "--check passed a freshly copied template that still carries <language>"
fi
# --check exits non-zero when it finds something, so capture before grepping:
# under `set -o pipefail` a pipeline would inherit that exit status.
OUT="$("$SCRIPT" --check "$GL_DIR" 2>&1 || true)"
case "$OUT" in
  *PLACEHOLDER*) ;;
  *) fail "--check did not name the unresolved placeholder: $OUT" ;;
esac

# --- an inline `placeholder:name` span is an unresolved placeholder too ---
PH_DIR="$TMP_DIR/placeholder-marker"
mkdir -p "$PH_DIR/docs/agents"
# shellcheck disable=SC2016  # backticks are literal, not command substitution
printf '# Issue tracker: GitHub\n\nIssues live as `placeholder:forge` issues.\n' \
  > "$PH_DIR/docs/agents/issue-tracker.md"
OUT="$("$SCRIPT" --check "$PH_DIR" 2>&1 || true)"
case "$OUT" in
  *"PLACEHOLDER"*"placeholder:forge"*) ;;
  *) fail "--check did not catch an unresolved \`placeholder:name\` span: $OUT" ;;
esac

# --- resolving it makes the document clean of that finding ---
printf '# Issue tracker: GitHub\n\nIssues live as GitHub issues.\n' \
  > "$PH_DIR/docs/agents/issue-tracker.md"
OUT="$("$SCRIPT" --check "$PH_DIR" 2>&1 || true)"
case "$OUT" in
  *"placeholder:"*) fail "--check still reported a placeholder after it was resolved: $OUT" ;;
esac

# --- an unresolved ```placeholder fence is caught the same way ---
# shellcheck disable=SC2016  # backticks are literal, not command substitution
printf '# Verification\n\n```placeholder\nthe one non-interactive command\n```\n' \
  > "$PH_DIR/docs/agents/verification.md"
OUT="$("$SCRIPT" --check "$PH_DIR" 2>&1 || true)"
case "$OUT" in
  *'```placeholder'*) ;;
  *) fail "--check did not catch an unresolved \`\`\`placeholder fence: $OUT" ;;
esac

# --- the template's own author-facing mention of the convention is not a
# leaked placeholder itself; a regression here would false-positive every
# freshly installed template on its own instructions ---
PH_COMMENT_DIR="$TMP_DIR/placeholder-comment"
mkdir -p "$PH_COMMENT_DIR/docs/agents"
# shellcheck disable=SC2016  # backticks are literal, not command substitution
printf '<!-- Replace every inline `placeholder` span. -->\n# Issue tracker: GitHub\n\nIssues live as GitHub issues.\n' \
  > "$PH_COMMENT_DIR/docs/agents/issue-tracker.md"
OUT="$("$SCRIPT" --check "$PH_COMMENT_DIR" 2>&1 || true)"
case "$OUT" in
  *"PLACEHOLDER"*) fail "--check flagged the template's own author instructions as an unresolved placeholder: $OUT" ;;
esac

# --- check leaves the document's language alone ---
MIXED_DIR="$TMP_DIR/mixed"
mkdir -p "$MIXED_DIR/docs/agents"
printf '# Issue tracker: GitHub\n\nWrite issue titles and descriptions in **Traditional Chinese** (繁體中文).\n標籤：個資與資安議題。\n' \
  > "$MIXED_DIR/docs/agents/issue-tracker.md"
# A stub document is behind on guarantees, so the run exits non-zero; what
# this case pins is that its language is not what --check objects to.
OUT="$("$SCRIPT" --check "$MIXED_DIR" 2>&1 || true)"
case "$OUT" in
  *"NOT ENGLISH"*) fail "--check objected to a document mixing languages: $OUT" ;;
esac

# --- check flags glab flags current glab rejects, the way
# setup-matt-pocock-skills' GitLab template writes them, and leaves the
# correct spellings alone ---
GLAB_DIR="$TMP_DIR/glab"
mkdir -p "$GLAB_DIR/docs/agents"
# shellcheck disable=SC2016  # backticks are literal, not command substitution
printf '%s\n' '# Issue tracker: GitLab' '' \
  '- List MRs: `glab mr list -O json`' \
  '- List issues: `glab issue list -F json`' \
  '- Comment: `glab mr note`, `glab mr update --label`' \
  > "$GLAB_DIR/docs/agents/issue-tracker.md"
OUT="$("$SCRIPT" --check "$GLAB_DIR" 2>&1 || true)"
for want in 'issue-tracker.md:3 glab mr list takes -F json' \
            'issue-tracker.md:4 glab issue list takes -O json' \
            'issue-tracker.md:5 bare glab mr note is deprecated'; do
  case "$OUT" in
    *"$want"*) ;;
    *) fail "--check did not report '$want': $OUT" ;;
  esac
done
GLAB_OK_DIR="$TMP_DIR/glab-ok"
mkdir -p "$GLAB_OK_DIR/docs/agents"
# shellcheck disable=SC2016  # backticks are literal, not command substitution
printf '%s\n' '# Issue tracker: GitLab' '' \
  '- List MRs: `glab mr list -F json`' \
  '- List issues: `glab issue list -O json`' \
  '- Comment: `glab mr note create <iid> -m "..."`, `glab mr note resolve <iid> <id>`' \
  > "$GLAB_OK_DIR/docs/agents/issue-tracker.md"
OUT="$("$SCRIPT" --check "$GLAB_OK_DIR" 2>&1 || true)"
case "$OUT" in
  *"GLAB"*) fail "--check flagged a correct glab spelling: $OUT" ;;
esac

# --- check reports a guarantee the document has lost, by name and origin ---
BEHIND_DIR="$TMP_DIR/behind"
mkdir -p "$BEHIND_DIR/docs/agents"
# Carries the language rule and nothing else the templates pin.
printf '# Issue tracker: GitHub\n\nWrite issue titles and descriptions in English.\n' \
  > "$BEHIND_DIR/docs/agents/issue-tracker.md"
OUT="$("$SCRIPT" --check "$BEHIND_DIR" 2>&1 || true)"
case "$OUT" in
  *"BEHIND"*) ;;
  *) fail "--check did not report a document behind the templates: $OUT" ;;
esac
case "$OUT" in
  *"the collapsed technical section"*) ;;
  *) fail "--check did not name the missing guarantee: $OUT" ;;
esac
case "$OUT" in
  *"issue-tracker.md, Description shape"*) ;;
  *) fail "--check did not say where in the template to read it: $OUT" ;;
esac
# Reading the guarantee list to find out what was actually looked for is
# archaeology the report should spare its reader.
case "$OUT" in
  *"looked for: /<details>/"*) ;;
  *) fail "--check did not show the pattern it matched with: $OUT" ;;
esac
# The one guarantee it does carry is not reported.
case "$OUT" in
  *"the language tickets are written in"*)
    fail "--check reported a guarantee the document carries: $OUT" ;;
esac

# A freshly copied template carries every guarantee, so only the placeholder
# check fires on it.
FRESH_DIR="$TMP_DIR/fresh"
mkdir -p "$FRESH_DIR"
"$SCRIPT" --forge github "$FRESH_DIR" >/dev/null
OUT="$("$SCRIPT" --check "$FRESH_DIR" 2>&1 || true)"
case "$OUT" in
  *"BEHIND"*) fail "a freshly copied template was reported as behind: $OUT" ;;
esac

# --- a guarantee stated across a hard-wrapped, indented line still counts ---
# Markdown wraps prose and indents continuation lines. Matching line by line
# made "personally\n   identifiable" invisible, which reported documents as
# behind on guarantees they plainly carried.
WRAP_DIR="$TMP_DIR/wrap"
mkdir -p "$WRAP_DIR/docs/agents"
cat > "$WRAP_DIR/docs/agents/pull-request.md" <<'DOC'
# Pull requests

Write PR titles, descriptions, and comments in **English**. **Git commit
messages are English**, imperative, subject under 72 characters.

2. Add a visual. Attachments must not contain personally
   identifiable information; use test data, masking, or cropping.
   Use Mermaid `flowchart` for a flow.

Exempt paths: documentation. Open a request as a draft, and never
without the developer asking.
DOC
OUT="$("$SCRIPT" --check "$WRAP_DIR" 2>&1 || true)"
for wrapped in "commit messages staying English" \
  "the rule against personally identifiable information"; do
  case "$OUT" in
    *"$wrapped"*) fail "a wrapped guarantee was reported as missing: $wrapped" ;;
  esac
done

# --- a GitLab repo's merge-request.md is checked as a request document ---
# It is a copy of the same template under another name; without this the
# request guarantees would silently apply to GitHub repos only.
GL_CHECK="$TMP_DIR/gl-check"
mkdir -p "$GL_CHECK/docs/agents"
printf '# Merge requests\n\nWrite MR titles and descriptions in English.\n' \
  > "$GL_CHECK/docs/agents/merge-request.md"
OUT="$("$SCRIPT" --check "$GL_CHECK" 2>&1 || true)"
case "$OUT" in
  *"merge-request.md no longer carries"*) ;;
  *) fail "--check did not apply the request guarantees to merge-request.md: $OUT" ;;
esac
# The origin still points at the template the copy came from.
case "$OUT" in
  *"pull-request.md,"*) ;;
  *) fail "--check did not cite the template a merge-request.md came from: $OUT" ;;
esac

# --- check flags @path in any docs/agents/*.md, not only the template docs ---
# gistui-style domain docs (architecture.md, conventions.md) are outside the
# four installed names, so placeholder/guarantee checks never see them.
AT_DIR="$TMP_DIR/atpath"
mkdir -p "$AT_DIR/docs/agents"
cat > "$AT_DIR/docs/agents/architecture.md" <<'DOC'
The renderer lives in @src/widget.ts.
Release config is (see `@.github/release.yml`).
Assign follow-up to @me.
The npm package is @types/node.
Email user@example.com.
uses: actions/checkout@v4
A markdown link is fine: [widget](src/widget.ts).
DOC
STATUS=0
OUT="$("$SCRIPT" --check "$AT_DIR" 2>&1)" || STATUS=$?
[ "$STATUS" -ne 0 ] || fail "--check passed a domain doc that still has @path: $OUT"
case "$OUT" in
  *"ATPATH"*"architecture.md"*@src/widget.ts*) ;;
  *) fail "--check did not name @src/widget.ts: $OUT" ;;
esac
case "$OUT" in
  *"ATPATH"*@.github/release.yml*) ;;
  *) fail "--check did not name @.github/release.yml inside backticks: $OUT" ;;
esac
for keep in '@me' '@types/node' 'user@example.com' 'checkout@v4' 'src/widget.ts)'; do
  case "$OUT" in
    *" $keep"*|*"@$keep"*) fail "--check flagged a non-path $keep: $OUT" ;;
  esac
done
# markdown links are not @path
case "$OUT" in
  *'](src/widget.ts)'*) fail "--check flagged a markdown link as @path: $OUT" ;;
esac

# @me, npm scopes, emails, and action@vN in a domain doc are clean
SAFE_AT="$TMP_DIR/atpath-safe"
mkdir -p "$SAFE_AT/docs/agents"
cat > "$SAFE_AT/docs/agents/conventions.md" <<'DOC'
Claim the issue with --add-assignee @me.
Install @types/node.
Contact user@example.com.
uses: actions/checkout@v4
copilot plugin install foo@akunzai-agent-skills
glab api projects/:id/uploads --method POST --form "file=@after.png"
See `src/widget.ts`.
DOC
OUT="$("$SCRIPT" --check "$SAFE_AT" 2>&1)" \
  || fail "--check rejected a domain doc with no @path: $OUT"
case "$OUT" in
  *"ATPATH"*) fail "--check reported ATPATH on a clean domain doc: $OUT" ;;
esac

# a path without an extension is still @path when that path exists in the repo
EXIST_AT="$TMP_DIR/atpath-exists"
mkdir -p "$EXIST_AT/docs/agents" "$EXIST_AT/scripts"
touch "$EXIST_AT/scripts/dev-up.sh"
printf 'Start with @scripts/dev-up.sh\n' > "$EXIST_AT/docs/agents/architecture.md"
STATUS=0
OUT="$("$SCRIPT" --check "$EXIST_AT" 2>&1)" || STATUS=$?
[ "$STATUS" -ne 0 ] || fail "--check passed @scripts/dev-up.sh: $OUT"
case "$OUT" in
  *"ATPATH"*@scripts/dev-up.sh*) ;;
  *) fail "--check did not name an extensionless path that exists: $OUT" ;;
esac

# --- check_at_path_refs scans a large file without crashing macOS's stock
# /bin/bash 3.2 ---
# The old implementation opened one `< <(... grep ...)` process substitution
# per line. On bash 3.2 that pattern leaks resources across iterations and
# the interpreter eventually aborts with SIGTRAP (exit 133) or SIGPIPE (exit
# 141), printing nothing -- silently skipping the whole --check run. The
# crash is a resource race (heap corruption from bash 3.2's own process-
# substitution bookkeeping), so its exact threshold is not deterministic;
# this fixture is sized well past the "a few hundred lines" the bug report
# observed crashing on. The fix scans the file in one pass (sed+grep behind
# a single process substitution), so this must still pass fast under both
# bash 5 (this repo's dev shell) and, explicitly, /bin/bash.
BIG_DIR="$TMP_DIR/bigcheck"
mkdir -p "$BIG_DIR/docs/agents" "$BIG_DIR/scripts"
touch "$BIG_DIR/scripts/dev-up.sh"
{
  echo "# Architecture"
  echo ""
  i=1
  while [ "$i" -le 900 ]; do
    echo "Paragraph $i explains a subsystem in plain prose with no file reference."
    i=$((i + 1))
  done
  echo "Start the dev server with @scripts/dev-up.sh"
  i=1
  while [ "$i" -le 900 ]; do
    echo "Paragraph $i explains another subsystem in plain prose with no file reference."
    i=$((i + 1))
  done
} >"$BIG_DIR/docs/agents/architecture.md"
[ "$(wc -l <"$BIG_DIR/docs/agents/architecture.md")" -gt 1500 ] \
  || fail "big fixture is not large enough to exercise the scan at scale"

for interpreter in bash /bin/bash; do
  STATUS=0
  OUT="$("$interpreter" "$SCRIPT" --check "$BIG_DIR" 2>&1)" || STATUS=$?
  [ "$STATUS" -eq 1 ] \
    || fail "$interpreter --check on the large fixture should exit 1, got $STATUS: $OUT"
  [ "$OUT" = "ATPATH      docs/agents/architecture.md:903 @scripts/dev-up.sh" ] \
    || fail "$interpreter --check on the large fixture printed unexpected output: $OUT"
done

# --- check names an always-human path that matches no file ---
HP_DIR="$TMP_DIR/human-paths"
mkdir -p "$HP_DIR/docs/agents" "$HP_DIR/api/src/db/Migrations" "$HP_DIR/web/src"
git -C "$HP_DIR" init -q -b main
touch "$HP_DIR/api/src/db/Migrations/1.sql" "$HP_DIR/web/src/settings.json" "$HP_DIR/ci.yml"
cat > "$HP_DIR/docs/agents/pull-request.md" <<'DOC'
## Risk tier

See `docs/outside-the-list.md`.

**Always-human paths** (`*` is a component):

- Present: `ci.yml`, `/web/src/`, `*/src/**/Migrations/`, `settings.json`,
  the `[tools]` pins
- Gone: `web/src/auth`, `*/src/Billing/`, `release.yml`

A change touching one is never Low.

**Enforced by the forge**: `.github/CODEOWNERS` is absent.
DOC
STATUS=0
OUT="$("$SCRIPT" --check "$HP_DIR" 2>&1)" || STATUS=$?
[ "$STATUS" -ne 0 ] || fail "--check passed always-human paths that match no file: $OUT"
GOT="$(sed -n 's/^STALEPATH .* path \(.*\), which matches no file$/\1/p' <<<"$OUT")"
# shellcheck disable=SC2016  # not an expansion
[ "$GOT" = 'web/src/auth
*/src/Billing/
release.yml' ] || fail "--check named the wrong always-human paths: $OUT"

# --- argument handling ---
if "$SCRIPT" --forge bogus "$TMP_DIR" >/dev/null 2>&1; then
  fail "an unknown forge should fail"
fi
if "$SCRIPT" "$TMP_DIR" >/dev/null 2>&1; then
  fail "installing without --forge should fail"
fi
if "$SCRIPT" --bogus "$TMP_DIR" >/dev/null 2>&1; then
  fail "an unknown option should fail"
fi

echo "setup-agent-ready-repo-install-templates tests passed"
