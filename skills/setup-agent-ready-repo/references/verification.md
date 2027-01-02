# Verification setup

## Finding the entrypoint

Read, in order, and stop at the first that starts the whole stack:
`mise.toml` tasks, `package.json` scripts, `Makefile` targets,
`compose.yml` / `docker-compose.yml`, an existing `scripts/setup*`, then
the `README`'s run section. What comes out is one command, not a
narrative.

Where a setup script exists but prompts, wrap it rather than rewriting
it. Where only prose exists, condense the prose into a command; do not
relocate the prose.

## Non-interactive contract

This applies to a script this skill writes. Where the project already has
one non-interactive command, record that command and skip the contract;
a wrapper exists only to satisfy a checklist, and it drifts.

A script, where one is warranted, must satisfy all five:

- **Mode detection, layered**: an explicit `--non-interactive` flag,
  then `NON_INTERACTIVE=true|false`, then `CI=true`, then stdin not
  being a TTY.
- **Fail fast on a typo.** A `NON_INTERACTIVE` or `CI` value that is
  neither true nor false exits non-zero. Silently falling back to
  interactive mode leaves an agent hanging with no diagnosis.
- **Never prompt.** A step needing a human aborts with a message naming
  the prerequisite. It does not ask.
- **Prove it came up.** A health endpoint, a port accepting a
  connection, or a command exiting zero. A running container is not
  evidence.
- **Bound the wait.** Give each long step, a test run above all, a
  wall-clock limit that fails the script. On expiry, report what was
  still running (the tests that started but never finished, a stack
  sample of the test process) before killing it. A framework's per-test
  time limit cannot end a test whose thread is blocked, and a hang with
  no limit leaves an agent waiting with no diagnosis.

A dependency's own log is often too quiet to show the request that
proves an integration. Raise its level for the check and restore the
repo's configuration afterwards, rather than concluding from silence.

## A suite that already fails

A legacy repo often has tests failing before anyone changes a line, and a
gate that is red on every run stops being read. Record the failures that
exist today in a file the entrypoint reads, make the gate pass when every
failure is listed, and state that the file only shrinks. Do not skip,
delete or mark the failing tests to get green: the list keeps them
visible, and a fix shows up as a line leaving it. Without the list, a
regression hides among failures nobody looks at any more.

## What the repo already documents

Link to what a `README` or `CONTRIBUTING.md` already says, and keep only
what is agent-specific. Where `AGENTS.md` already lists build and test
commands, `verification.md` becomes their single source and the
`AGENTS.md` entry shrinks to the pointer.

## Sweeping after the move

Where `AGENTS.md`'s build and test commands moved into `verification.md`,
grep the source tree, not Markdown and config alone. A doc comment naming
an `AGENTS.md` section outlives the move as readily as a task-runner
comment does, and it is the hit a docs-only sweep misses. Run the sweep
even where this skill relocated nothing: it catches whatever moved things
last, not only this skill's move.

## Human prerequisites

Installing tools, `mkcert -install` and friends, anything needing sudo,
obtaining credentials, setting CI secrets. These go into
`verification.md` as a checklist and into the script as fail-fast
checks.

**Test a credential for presence, never print it.** `[ -n "${VAR:-}" ]`
answers the only question a prerequisite check asks. A bare expansion,
an `echo`, or a `set -x` around one puts the value in the transcript,
and a transcript is not a place a secret can be taken back from — the
remedy is rotation, paid by whoever owns the credential. This applies to
every `.env` line, not only the ones that look secret.

### Local hostnames without editing hosts

When local verification needs named hostnames (multi-service TLS, SSO, or
reverse proxies), prefer `*.localhost` (RFC 6761 §6.3) over `.local` or
custom `/etc/hosts` entries so developers on locked-down machines do not
need admin privileges to edit the hosts file. When containers are
involved, keep three caveats in mind: inter-container calls still need
Compose `networks.<net>.aliases`, container-to-host callbacks need
`extra_hosts: ["<name>.localhost:host-gateway"]`, and `curl 7.85+`
resolves `*.localhost` to loopback even inside containers (ignoring DNS
and Compose aliases).

### Shared secrets

When developers and CI need the same secret, give it one store both
read, and record the store and the name, never the value:

- **GitLab**: a project Secure File. A developer downloads it with
  `glab securefile download --name <file> --path <dest>` (Developer
  role); a CI job downloads it with `CI_JOB_TOKEN`. Renewal replaces the
  file. For many secrets, keep them sops/age-encrypted in git, where
  review, key-name diffs, history and per-branch values stay, and put
  only the age key in the Secure File.
- **GitHub**: Actions secrets are CI-only and write-only, so developers
  read from a team vault, or from a sops/age file in git whose key sits
  in both an Actions secret and the vault.
- **A key pasted in an issue** lives on in its edit history, notification
  mail and search: move it to the store, then retire the old copy by
  rotating the key or deleting the whole issue once no branch points to it.

The setup script fetches the file, and fetches it again when the local
copy no longer decrypts. `AGENTS.md` names the store as one agents leave
to a person.

### A setup script for people

Built only when the developer asks, with the `wizard` skill. It is a
layer over the entrypoint, never a second implementation of it:

- **The entrypoint owns every check.** Give it a check subcommand (a
  `doctor` task, say) that reports each prerequisite as passing or
  failing without prompting. The wizard walks only what needs a person —
  opening a token page, hidden entry, a choice between installed tools —
  then finishes by running that same check. A wizard with checks of its
  own drifts from the ones agents run.
- **It refuses to run without a person.** Apply the layered mode
  detection above; in non-interactive mode it exits non-zero naming the
  check command agents run instead. The wizard template ships no such
  guard, so add it below the template's stages marker.
- **A choice persists where the check reads it**, such as a key in a
  gitignored `.env`, so an agent's later run uses the person's choice
  without asking.

`verification.md` names both: the script for people, the check for
agents.

## Container engine

A compose file this skill adds — mocks, or anything else — runs under
both `docker compose` and `podman compose`:

- **Fully qualified image names** (`docker.io/<owner>/<image>:<tag>`).
  Podman may prompt for a registry on a short name, which breaks the
  never-prompt rule. Take the tag from the registry, not from memory.
- **`:z` on every bind mount**, or containers on an SELinux host cannot
  read the mounted files. Docker accepts the same option.

The entrypoint picks the engine in order: an explicit variable such as
`CONTAINER_ENGINE`, then the same key in the gitignored `.env`, then
whichever engine answers `<engine> info`. Any other value exits non-zero;
an engine that is installed but stopped exits naming how to start it.

Prove the engine rather than assume it: bring the file up under each
engine available and confirm a mounted file is served, not only that the
containers run. An engine this machine lacks goes under the unverified
section.

## Ports, with several agents at once

Two strategies, chosen by how the project is reached.

**Reached by port** — derive a fixed offset from the worktree path, and
parameterise the compose ports minimally as `${SERVICE_PORT:-8080}`,
keeping the current value as the default so unset behaviour is
unchanged. Write the resolved ports to a runtime file the agent reads,
so nothing has to guess where the app is listening.

**Reached by hostname or TLS** — offsetting the port breaks the URL, so
this does not apply. Record in `verification.md` that only one agent runs
the environment at a time, and the status command that shows whether it is
up. Name a lock file only if a script creates and checks it; a lock that
nothing takes tells the next agent it is safe when it is not.

## Mocks

Opt-in, and scaffold only. Add the service, an empty mapping directory,
and a documented way to add a scenario. Stop there.

Real stubs encode business rules — which identifier is matched, which
account gets the non-empty response — that cannot be derived from client
code. A generated stub passes while asserting nothing, which is worse
than no mock at all. Suggest filing a ticket to implement them.

Pick the tool by probing what the project already uses. Otherwise
propose by protocol: HTTP takes WireMock, Mockoon, or msw; LDAP takes an
openldap container; a database takes the real database in a container
rather than a mock.

## A remote test environment

Write this section only when CI really deploys somewhere; otherwise say
there is none, so no agent waits on a deploy that never comes.

Record three things and no more: how to reach it, where credentials come
from — the vault or variable name, never the value — and whether the
agent may deploy to it. That flag defaults to no.

Deploying to a shared environment affects other people's work, and an
agent's judgement about whether now is a safe moment is not reliable.
Opening it up should be a deliberate act by the developer, not a
checkbox during setup.

Evidence captured from such an environment carries two extra
requirements, because it is shared and its data may be real:

- **Cite the source**: the pipeline or deployment id and the commit SHA.
  Without them the evidence cannot be tied to this change rather than to
  someone else's deploy.
- **Assume PII is present** unless the environment is known to hold only
  test data. Mask, crop, or use a dedicated test account.

## Recording what could not be verified

An explicit section, not a silent omission. Each entry names the path
that went unverified and why — missing credentials, a service this repo
does not run, a device that is not available. A document that quietly
claims full coverage is worse than one that admits a gap.

A check this machine cannot run is not a gap either when another one can.
Where a check needs a platform or architecture (an x64-only native
library, a Windows-only server), record which machine or CI job runs it.
A note that it "cannot run locally" sends the next agent to the unverified
section instead of to the machine that would have run it.

A gap you could have closed is not a gap. Check each entry against what
this session already probed: a dependency you saw running is a reason to
run the check, not a reason to record it as unrunnable. A check you
merely skipped belongs in the hand-back, named as untried — the document
records what this repo cannot verify, not what this session did not get
to.
