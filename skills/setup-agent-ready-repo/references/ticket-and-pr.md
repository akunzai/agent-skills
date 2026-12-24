# Ticket and request conventions

What goes into `issue-tracker.md` and into `pull-request.md` /
`merge-request.md`. Use the forge's own vocabulary throughout: pull
request and `gh` on GitHub, merge request and `glab` on GitLab.

## Where issues are actually tracked

A working `gh`/`glab` probe only proves the code forge; it is not
evidence that the team's issues live in that forge's own tracker rather
than another tool. Propose the forge above as the default and ask the
developer to confirm or name the real one — do not guess or list
specific external tools.

When the developer confirms the forge's own tracker, install
`issue-tracker.md` as usual. When they name another tool,
`issue-tracker.md` documents that tool by name and whatever CLI or MCP
commands the developer already has configured for it — never invented
ones. When none is configured yet, say so and point at `find-skills` or
`skills-manager` to locate or install one; that is their job, not this
skill's.

## Probing for the defaults to propose

- **Labels**: read the repo's own with the page size raised
  (`gh label list --limit 100`, `glab label list --per-page 100`) — both
  default to 30, so a label further down reads as missing. Inventing a
  label vocabulary, or importing one from another project, produces
  labels nobody uses; a missing label is a conversation with the
  maintainer.
- **Always-human paths and their enforcement**: read `CODEOWNERS`
  (`.github/`, `.gitlab/`, `docs/`, or the root) and the default branch's
  rules (`gh api repos/{owner}/{repo}/rules/branches/<default>`; on GitLab,
  `glab api projects/:id/approval_rules`). Read only. A response that does
  not settle what is enforced, a permission error included, is recorded as
  unknown, never guessed. Propose CI workflows plus whatever those files
  already single out, and the files that pin what the build pulls in: a
  lockfile or central package-version file, and any vendored binaries
  checked into the tree. A change there alters what runs without touching
  a line of product code, and a revert of it does not always restore the
  environment the old build ran in.
- **Request titles**: default to no Conventional Commit prefix, whatever
  merged history shows; a prefix in old titles is a habit, not a rule.
  Propose one only where the developer names a tool that reads the title
  (release notes built from titles, a commitlint check on them), and then
  match what that tool expects.

## A forge-native request template

Where the repo already has `.github/PULL_REQUEST_TEMPLATE.md` or
`.gitlab/merge_request_templates/`, that template stays authoritative on
structure and the document says so. Generating one is opt-in, produces a
skeleton only, and marks any Related Issue section as dropped when no
issue is tracked.

## Forge approval settings

The request document records the tier and what the forge enforces; it
cannot make the forge enforce anything. Changing protection is a repo
admin's act, so this offer writes a checklist into `verification.md`'s
Human prerequisites and changes no setting:

- [ ] `CODEOWNERS` lists the always-human paths, and the default branch
      requires code-owner review.
- [ ] New commits dismiss earlier approvals.
- [ ] No bot account is a required approver.
- [ ] Unresolved review threads block the merge.

On GitHub, where the `claude-approvals` skill is installed, approving
low-risk changes automatically is its job; point there rather than
describing a policy file here.

## Body shape

Issues and requests share one shape, top to bottom:

1. **A plain-language opening.** What a product manager or a new
   engineer would observe: the symptom, or the request. No file paths,
   function names, or line numbers unless the reader cannot otherwise
   find the thing.
2. **A visual, inline.** Only formats the forge renders in the
   description itself. A link to an external artifact and a raw HTML or
   SVG file both fail this test. It stays above the fold even when it is
   the verification evidence: a recording collapsed with the verification
   notes is one most readers never open.
3. **A collapsed technical trailer.** Everything an implementer needs —
   suspected cause, code paths, repro commands, log excerpts — inside
   `<details><summary>` so it does not push the human summary below the
   fold.

A request adds two visible sections between the visual and the trailer:
**Risk**, then **Verification**. Both are what a reviewer decides on, so
neither goes into the trailer; the commands behind the verification do.

## Two kinds of issue

The shape above serves a **report or request**: a human reads it and
decides what to do. An issue an **agent implements from** inverts the
priority, so it gets its own shape in
[templates/issue-tracker.md](../assets/templates/issue-tracker.md): acceptance
criteria, scope in and out, and how to verify all sit above the fold,
and `<details>` holds only background.

Putting acceptance criteria in the collapsed section is the failure to
avoid. It is the one part the implementer must read, and the one part a
skim will miss.

## Choosing the visual

The table is in [templates/pull-request.md](../assets/templates/pull-request.md),
which ships into the repo and has to stand alone there. Apply it to the
issue document too. It keys the visual to what changed rather than to
what is easy to capture, caps a ticket at one diagram unless it is a
before-and-after pair, and pairs before with after so a reviewer
compares rather than infers.

## Evidence rules

- **No personally identifiable information** in any attachment. Use test
  data, masking, or cropping. This is not a judgement call about whether
  a field looks sensitive.
- **Local capture identifies as much as a shared environment does.** A
  terminal or desktop capture on the developer's own machine carries
  their account's real data, their username, and their home paths, and a
  CLI or TUI is normally captured exactly that way. Assert on the frame,
  a marker, or fixture data rather than on whatever the tool happened to
  be showing.
- **Attach the file from the CLI.** Both forges upload local media
  through a repeatable `--attach` flag, but place it differently.
  - `gh pr create --attach './after.png#Tree after'`, and the same flag on
    `gh pr edit|comment` and `gh issue create|edit|comment`: alt text
    follows the path after `#`, and a path the body already references as
    `![alt](./after.png)` is rewritten in place to point at the uploaded
    asset. The flag does not cover GitHub Enterprise Server, and it needs
    push access to the repository, so a fork-based contributor still falls
    back to the placeholder below.
  - `glab mr create --attach ./after.png`, still marked experimental, only
    appends the file to the end of the body, with the file name as alt
    text. A local path in the body is left as is and renders as a broken
    image. For a before/after table, upload first with
    `glab api projects/:id/uploads --method POST --form "file=@after.png"`
    and write the returned `url` into the body.

  Read the published body back and check that no local path is left.
  Confirm the flags against the installed binary's
  `--help` rather than from memory: it is recent, and an agent that
  assumes attachment is impossible falls back to a placeholder for a
  visual it could have uploaded.
- **When capture is genuinely impossible, leave a named placeholder**
  rather than omitting the visual silently, so the gap is visible in review:
  `<!-- screenshot pending: before -->`,
  `<!-- screenshot pending: after -->`,
  `<!-- recording pending: <what it should show> -->`.
- **A rule nobody checks erodes.** In one repo whose request document
  already required before/after screenshots, 11 of 19 merged requests
  that changed views or styles carried no attachment. Where the team
  agrees, propose a request-pipeline job that fails when the diff
  touches UI paths and the description has neither an upload link nor
  an explicit opt-out with a reason (`<!-- no-visual: <reason> -->`).
  Read the full description through the API: GitLab's
  `CI_MERGE_REQUEST_DESCRIPTION` stops at 2700 characters. Editing a
  description starts no pipeline, so the failure message says to retry
  the job. Propose it; do not add it unasked, since it gates every
  contributor.
- Recordings go in as the forge's own inline player where one exists.
  Scope the recording to the flow, not to a whole test run, and stay
  under the forge's attachment cap.

## Issue linking in requests

When a forge template includes a Related Issue section:
- Link the issue with `Closes #N`, `Fixes #N`, or `Resolves #N` only when merge should auto-close it.
- Use `Part of #N` or `See #N` for epic tracking or multi-PR tasks.
- If there is no tracked issue for the request, drop the Related Issue section or mark it as none — never leave an unlinked `Closes #` or empty issue marker.

## Commit messages

English, imperative, subject under 72 characters, regardless of the
language chosen for tickets. They live in history and get searched by
tooling. State this in the request document, next to the commit rules,
so it is where an agent about to commit will read it.

## Tests landing with behaviour

Express it as paths, never as "add tests" — the vague form reliably
decays into nothing.

- **Product logic paths**: the source directories whose changes must
  land with their tests in the same request. Propose these from the repo
  layout; the developer edits.
- **Exempt paths**: documentation, Markdown, CI configuration, scripts,
  and dependency bumps with no behaviour change.
- **The escape hatch**: for code that is structurally untestable —
  configuration classes, all-static factories — say so in the
  description and name what covers it instead.

No coverage threshold. A reviewer judges whether the new behaviour is
actually exercised, not whether a number moved.

## Review readiness

Two orders, one invariant: **nothing unverified enters review.**

- **Local verification**, the default. Verify, then open the request
  with the evidence.
- **Deployed verification**, where only an environment CI deploys can
  exercise the change. Open the request as a draft
  (`gh pr create --draft`, `glab mr create --draft`), let the pipeline
  deploy, verify against it, attach the evidence, and only then mark it
  ready for review.

Which order applies is decided per change, from the paths it touches.
`verification.md` lists the areas that need deployed verification. Most
repos are mixed, so this is a per-change call rather than a project-wide
flag.

Open a request, draft included, only when the developer asks for one.
