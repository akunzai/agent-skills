<!-- Template. Name the file pull-request.md on GitHub, merge-request.md on GitLab. -->
<!-- Replace every <angle placeholder> and every inline `placeholder` span;
     delete lines that do not apply. The sample body under Description shape
     keeps its placeholders: they are for whoever writes a request. -->

# <Pull | Merge> requests

Write <PR | MR> titles, descriptions, and comments in **<language>**.
**Git commit messages are English**, imperative, subject under 72
characters — they live in history and get searched by tooling.

<!-- If the repo has a native template, say so and stop duplicating it:
This repo's `<.github/PULL_REQUEST_TEMPLATE.md | .gitlab/merge_request_templates/X.md>`
is authoritative on structure. What follows only adds what it does not say. -->

## Preparing

- Work on a feature branch. Never prepare a request from the default branch.
- Use a concise descriptive title with no Conventional Commit prefix,
  because one request may carry more than one kind of change.
  <Only where the developer named a tool that reads the title (release
  notes built from titles, a commitlint check on them): prefix the title
  with a Conventional Commit type, matching it.> Delete that line unless
  it applies.
- Link the issue (`Closes #<n>`) in the native template's Related Issue
  section, or at the end of the opening where there is none. If
  there is no tracked issue, drop it — never leave an unlinked
  `Closes #` or empty issue marker.
- **Do not open a request, draft included, without the developer asking.**
- A request built on another one that has not merged yet targets that
  request's branch, says in its opening which request merges first, and is
  retargeted to the default branch once that one merges.
- Open a request with `<gh pr create | glab mr create>` and update it with
  `<gh pr edit | glab mr update>`.

## Description shape

<!-- Where a native template dictates the structure, delete the sample body
     and say which of its sections hold the risk and the verification.
     Translate the two headings, here and below, into the request language. -->

In this order, so a reviewer finds each part in the same place:

1. A plain-language opening, without a heading: what changed and why, as a reviewer who did
   not write it would need it.
2. A visual the forge renders inline, chosen by what changed:

   | Change | Visual |
   | --- | --- |
   | Flow or state transition | Mermaid `flowchart` / `stateDiagram` |
   | Cross-service or API interaction | Mermaid `sequenceDiagram` |
   | Data model | Mermaid `erDiagram` |
   | Appearance | Before/after screenshots |
   | Multi-step interaction | Short recording |
   | Backend or library only | None; test output instead |
   | Build, packaging or dependencies | None; a before/after inventory of the built output instead |

   Pair before and after. At most one diagram unless it is such a pair.

   In a Mermaid label, write a path parameter as `:id`, not `{id}` — `{}`
   opens a rhombus node and fails the parse — and break lines with `<br/>`,
   not `\n`, which is not a line break inside a quoted label.

   Upload the file with
   `<gh pr create --attach './after.png#After' | glab api projects/:id/uploads --method POST --form "file=@after.png">`.
   `<gh rewrites ![alt](./after.png) in the body to the uploaded asset | Write the returned url into the body; glab mr create --attach only appends to its end>`.
   After opening the request, read the description back and check that no
   local path is left. Only when capture is genuinely impossible, leave a
   named placeholder comment.
3. `## Risk`: the risk tier and its reason, and for some changes what covers
   the risk (Risk section, below).
4. `## Verification`: what was verified and the result, in a few lines or one
   table, then what was not verified and why. The commands go in the trailer.
5. A collapsed technical trailer holding implementation notes, the commands
   behind the verification, and lessons learned. A recording or screenshot
   stays in the visual above, even when it is the verification evidence.
   Skip affected paths — the forge's own diff view already shows those.

```markdown
<what changed and why>

Closes #<n>

<visual, when the table above asks for one>

## Risk

**Medium** — <what the change touches that sets the tier>

## Verification

<what was verified, and the result>

Not verified: <what, and why; leave the line out when nothing is missing>

<details>
<summary>Technical details</summary>

<implementation notes, commands, lessons learned>

</details>
```

<!-- Keep the line below even when the visual guidance above is cut
short. It is the one rule whose absence costs someone else. -->
**No personally identifiable information in any attachment**, whatever
you end up attaching. `verification.md`'s capture rules say what that
means here.

## Risk section

### Risk tier

Every request has a `## Risk` section. Its first line is the tier and the
reason, set by what the change touches, not by who wrote it, such as
`**Medium** — changes how retries back off`. For most requests that line is
the whole section.

| Tier | The change touches |
| --- | --- |
| Low | Documentation, copy, tests only, or an addition behind a flag that ships off |
| Medium | Any other behaviour |
| High | An always-human path below, or what a plain `git revert` would not undo; it also states what covers the risk when the part below asks for it |

<!-- A repo with one maintainer has no second reviewer to give High a
     meaning: delete its row and fold what it covers into Medium. -->

**Always-human paths**: `placeholder:paths`, such as CI workflows, auth,
billing, release, dependency versions (a lockfile or central package
file), and vendored binaries. A change touching one is never Low.

<!-- One backtick path or glob each, for every component of a monorepo.
     install-templates.sh --check reports one that matches no file. -->

**Enforced by the forge**: `placeholder:what CODEOWNERS or approval rules require, or nothing yet`.
The tier names the risk; only that enforcement decides how many approvals
a merge needs.

An agent's or bot's approval never counts as a person's. On a request an
agent wrote, the person who directed the agent is its accountable author.

### What covers the risk

Only when a plain `git revert` would not undo the change or an external
consumer is affected, add these three points under the tier line, not in a
section of their own. A known risk is mergeable when evidence and a
mitigation cover it:

- **Impact**: what could go wrong and who notices — which users, consumers, or
  downstream systems — and how soon.
- **Evidence**: the tests, CI jobs, smoke output, or staging check that
  exercise the risky path. Confirm a CI job actually ran on this change; a
  job skipped by a path filter is no evidence.
- **Mitigation**: what limits the damage — a backup and restore path, a
  feature flag, a staged rollout, or written confirmation from whoever runs
  an external dependency.

With neither evidence nor mitigation, say so and keep the request a draft.

## Tests land with the behaviour

- **Product logic**: `placeholder:paths`. A change here lands with its tests in the
  same request.
- **Exempt**: `placeholder:paths` — documentation, CI configuration, scripts, and
  dependency bumps with no behaviour change.
- **Structurally untestable** code — configuration classes, all-static
  factories — is declared in the description, naming what covers it instead.

No coverage threshold. The reviewer judges whether the new behaviour is
actually exercised.

## Review readiness

Nothing unverified enters review. Two orders satisfy that:

- **Default**: verify locally per `verification.md`, then open the
  request with the evidence.
- **When only a deployed environment can verify** — see the list in
  `verification.md` — open the request as a draft
  (`<gh pr create --draft | glab mr create --draft>`), let the pipeline
  deploy, verify against it, attach evidence citing the pipeline or
  deployment id and the commit SHA, then mark it ready.

The description's `## Verification` section states which paths were verified
and which were not, with the reason.
