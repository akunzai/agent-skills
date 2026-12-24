# Issue tracker: GitHub

Issues and PRDs for this repo live as GitHub issues. Use the `gh` CLI for all
operations; it infers the repo from `git remote -v` when run inside a clone.

Write issue titles and descriptions in **English**. This file itself stays
English throughout, sample blocks included, so it reads one way to every model.

## Conventions

- **Create an issue**: `gh issue create --title "..." --body-file <file>`. For a multi-line body, pass `-` and feed a quoted heredoc on standard input; never nest the heredoc in `$(...)`, which bash 3.2 breaks on an apostrophe.
- **Read an issue**: `gh issue view <number> --comments`, filtering comments by `jq` and also fetching labels.
- **List issues**: `gh issue list --state open --json number,title,body,labels,comments --jq '[.[] | {number, title, body, labels: [.labels[].name], comments: [.comments[].body]}]'` with appropriate `--label` and `--state` filters.
- **Comment on an issue**: `gh issue comment <number> --body "..."`
- **Apply / remove labels**: `gh issue edit <number> --add-label "..."` / `--remove-label "..."`
- **Close**: `gh issue close <number> --comment "..."`

Title: a concise descriptive phrase. This repo's merged history prefixes issue
titles with the same Conventional Commit type the eventual commit will use
(`feat(<skill>): …`, `fix(<skill>): …`, `spec: …`, `docs(<skill>): …`), so keep
that shape when the issue already names its target skill.

## Verify before filing

A ticket that says how the system behaves today states only what its filer
checked. That covers a bug, a report of existing behaviour, and the
current-state part of a feature request ("there is no X today").

- Search first: open and closed issues, by symptom and by code symbol
  (`gh issue list --state all --search "<terms>"`;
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
- A security finding is never a public issue: report it through GitHub
  private vulnerability reporting as `SECURITY.md` says, describe the class
  of problem rather than a working payload, and wait for the developer's
  go-ahead.
  A public ticket found on the way does not hint at it.

## Description shape

1. Open with what a maintainer or a new contributor would observe: the symptom
   or the request, in plain language. Skip file paths and function names unless
   the reader cannot otherwise locate the issue.
2. Add a visual the forge renders inline — a Mermaid diagram for a flow or a
   decision tree, a terminal recording for a CLI or hook behaviour. In a
   Mermaid label, write a path parameter as `:id`, not `{id}`, and break
   lines with `<br/>`, not `\n`. Skip formats
   the description editor cannot render, such as a link to an external artifact
   or a raw HTML or SVG file. Attachments must not contain personally
   identifiable information; use test data, masking, or cropping. Upload with the
   repeatable `--attach` flag (`gh issue create --attach './bug.png#The error state'`);
   alt text follows the path after `#`. Only when capture is genuinely impossible,
   leave `<!-- screenshot pending: <what it should show> -->` rather than omitting
   it silently.
3. Close with a collapsed technical section, so it does not push the human
   summary below the fold:

```markdown
<details>
<summary>Technical details</summary>

<everything an implementer needs — for example, suspected cause, related
code paths, repro commands, log excerpts>

</details>
```

## Spec issues

An issue an agent will implement from carries a different shape, because its
reader is building rather than triaging. Acceptance criteria stay above the
fold; only background goes into `<details>`.

```markdown
<one paragraph: the observable outcome>

## Acceptance criteria

- [ ] <checkable statement about observable behaviour>
- [ ] <one per criterion; a reviewer can tick these without reading code>

## Scope

- In: <paths or areas>
- Out: <what this issue deliberately does not change>

## Verification

<how to prove it works, per `docs/agents/verification.md`; say here when a
Waza suite under evals/<skill>/ is the only thing that can cover it>

<details>
<summary>Technical details</summary>

<only background — for example, related code paths, prior art, log
excerpts, open questions>

</details>
```

An issue with unanswered open questions is not ready to implement. Say so in
the issue rather than letting an agent guess.

## Labels

This repo's own labels, read from `gh label list --limit 100`. The CLI defaults
to 30 and reports that page as the whole set, so a label past the first page
reads as absent. Nothing here invents a vocabulary; when a label really is
missing, that is a conversation with the maintainer, not a label to create.

- **Required on every issue**: none.
- **Applied when it applies**: `bug`, `enhancement`, `documentation`,
  `question`, `duplicate`, `invalid`, `help wanted`, `good first issue`.
  `breaking` marks a change that needs user attention or migration.
- **Applied by automation, not by hand**: `ci`, `refactor`, `tests`, and
  `chore` come from `pr-labeler.yml` and the branch prefix; `dependencies`,
  `github_actions`, and `javascript` from Dependabot.
- **Triage roles**: owned by `docs/agents/triage-labels.md`, not repeated here.

## Pull requests as a triage surface

**PRs as a request surface: no.** External PRs are reviewed as PRs, not triaged as feature requests.

GitHub shares one number space across issues and PRs, so a bare `#42` may be either — resolve with `gh pr view 42` and fall back to `gh issue view 42`.

## When a skill says "publish to the issue tracker"

Create a GitHub issue.

## When a skill says "fetch the relevant ticket"

Run `gh issue view <number> --comments`.
