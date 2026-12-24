<!-- Template. Replace every <angle placeholder> and every inline
     `placeholder` span; delete lines that do not apply. -->

# Issue tracker: <GitHub | GitLab | other>

Issues live as `placeholder:forge` issues. Use the `<gh | glab>` CLI for all
operations; it infers the repo when run inside a clone.

<!-- When issues live outside this repo's code forge, in another tool the
     developer named — replace the heading's forge name with that tool's,
     and every `<gh | glab>` command below with the CLI or MCP calls the
     developer already has configured for it. Keep each verb
     (create, view, list, comment, label, close) even when the mechanism
     changes, so an agent reading this recognizes the operation. Do not
     invent commands for a tool with no CLI or MCP configured yet: name
     the gap instead and point at `find-skills` or `skills-manager` to
     locate or install one. -->

Write issue titles and descriptions in **<language>**.

## Conventions

- **Create**: `<gh issue create --title "..." --body-file <file> | glab issue create --title "..." --description-file <file>>`. For a multi-line body, pass `-` and feed a quoted heredoc on standard input; never nest the heredoc in `$(...)`, which bash 3.2 breaks on an apostrophe.
- **Read**: `<gh | glab> issue view <number> --comments`
- **List**: `<gh issue list --state open --json number,title,labels | glab issue list -O json>`
- **Comment**: `<gh issue comment <number> --body "..." | glab issue note <number> --message "...">`
- **Label**: `<gh issue edit <number> --add-label "..." | glab issue update <number> --label "...">`
- **Close**: `<gh | glab> issue close <number>`

Use a concise descriptive title with no Conventional Commit prefix.

## Verify before filing

A ticket that says how the system behaves today states only what its filer
checked. That covers a bug, a report of existing behaviour, and the
current-state part of a feature request ("there is no X today").

- Search first: open and closed issues, by symptom and by code symbol
  (`<gh issue list --state all --search "<terms>" | glab issue list --all --search "<terms>">`;
  the default lists open issues only), and read the matches, not only their
  titles. If one matches, add the new evidence to it, or reopen it with
  that evidence, instead of filing a duplicate.
- Reproduce it, confirm it with a test, or at least read the code it cites
  yourself. A claim from another agent, a subagent, a review or a scanner
  is a lead until you have done one of these; it overstates or misreads
  often enough that filing it unchecked costs the reader more than it saves.
- A reproduction counts only if it fails where the ticket says it does:
  the same line in the stack trace, or the same step, beside a control
  case that succeeds. One that fails earlier reproduces something else.
- A test confirms it only if you ran it, or it is committed and passed in
  CI. Another agent's throwaway test is still a lead: ask for it as a patch
  and rerun it.
- Reading the code is not enough on its own: also check that a user can
  reach it (a menu entry, route, permission or configuration that leads
  there). Unreachable code is a cleanup note, not a defect. Reachability
  covers the data too: when nothing in the product creates the records the
  path needs, ask whether they exist in production before asking how the
  path should behave.
- Say which one you did: reproduced (with the steps), confirmed by a test,
  or read in the code only. A finding read in the code only says it was not
  reproduced and goes to triage (`docs/agents/triage-labels.md` when the
  repo has one), unless the owner has already stated the expected
  behaviour and the fix starts with a failing test.
- Cannot check it at all, for example a filer without the code or a test
  environment: say "not verified" plainly in the ticket, record where the
  claim came from, and send it to triage rather than guessing.
- Write impact and severity as observed. Anything beyond that, such as how
  many users it reaches, data loss, or a security consequence, is marked as
  inference or left out.
- The same applies to dismissing or closing a ticket: the comment states
  only what was checked.
- A security finding is filed confidential, describes the class of problem
  rather than a working payload, and waits for the developer's go-ahead.
  A public ticket found on the way does not hint at it.

## Description shape

1. Open with what a product manager or a new engineer would observe: the
   symptom or the request, in plain language. Skip file paths and
   function names unless the reader cannot otherwise locate the issue.
2. Add a visual the forge renders inline — a screenshot or recording for
   a UI bug, a Mermaid diagram for a flow or state problem. In a Mermaid
   label, write a path parameter as `:id`, not `{id}`, and break lines
   with `<br/>`, not `\n`. Skip formats
   the description editor cannot render, such as a link to an external
   artifact or a raw HTML or SVG file. Upload it with the repeatable `--attach` flag
   (`<gh issue create --attach './bug.png#The error state' | glab issue create --attach ./bug.png>`);
   `<alt text follows the path after # | glab appends it to the end of the body>`. Only when capture is genuinely
   impossible, leave `<!-- screenshot pending: <what it should show> -->`
   rather than omitting it silently.
3. Close with a collapsed technical section, so it does not push the
   human summary below the fold:

```markdown
<details>
<summary>Technical details</summary>

<everything an implementer needs — for example, suspected cause, related
code paths, repro commands, log excerpts>

</details>
```

<!-- Keep the line below even when the visual guidance above is cut
short. It is the one rule whose absence costs someone else. -->
**No personally identifiable information in any attachment**; use test
data, masking, or cropping.

## Spec issues

An issue an agent will implement from carries a different shape, because
its reader is building rather than triaging. Acceptance criteria stay
above the fold; only background goes into `<details>`.

```markdown
<one paragraph: the observable outcome, in <language>>

## Acceptance criteria

- [ ] <checkable statement about observable behaviour>
- [ ] <one per criterion; a reviewer can tick these without reading code>

## Scope

- In: <paths or areas>
- Out: <what this issue deliberately does not change>

## Verification

<how to prove it works, per `docs/agents/verification.md`; say here when
this needs a deployed environment rather than a local run>

<details>
<summary>Technical details</summary>

<only background — for example, related code paths, prior art, log
excerpts, open questions>

</details>
```

Use the vocabulary the project already defines for its domain, so the
issue, the tests, and the code name the same things.

An issue with unanswered open questions is not ready to implement. Say
so in the issue rather than letting an agent guess.

## Labels

This repo's own labels, read from
`<gh label list --limit 100 | glab label list --per-page 100>`. Both CLIs
default to 30 and report that page as the whole set, so a label past the
first page reads as absent. Do not write a label count into this file
either: the count a CLI prints is the page it fetched, a total copied out
of it reads as authoritative so nobody re-derives it, and it is wrong from
the next label onward. Nothing here invents a vocabulary; when a
label really is missing, that is a conversation with the maintainer, not
a label to create.

Check the other documents under `docs/agents/` before listing. Where one
already owns part of this vocabulary — `triage-labels.md` owns the triage
roles — point at it and list only what it does not cover. A label named in
both places has two owners and one of them goes stale on the next rename.

- **Required on every issue**: `placeholder:labels, or "none"`
- **Applied when it applies**: `placeholder:labels and what each one means`

## Epic issues

<!-- Delete this section when nothing here rolls up into a body of work
     tracked as a unit. The forge's own epic skill owns the mechanics; this
     file only records which surface this repo uses. -->

`placeholder:what aggregates a body of work here` is the aggregating item,
and it is the single source of truth for that work rather than something an
implementer picks up.

**When it records numbers**, say where each came from and when a row may be
added; otherwise the next agent fills the table from whatever is at hand and
the rows stop being comparable.

## When a skill says "publish to the issue tracker"

Create a `placeholder:forge` issue.

## When a skill says "fetch the relevant ticket"

Run `<gh | glab> issue view <number> --comments`.
