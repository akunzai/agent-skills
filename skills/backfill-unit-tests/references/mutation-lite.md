# Mutation-lite at scale

One hand-made mutation per new test is enough for a handful of tests. Past
about ten, script it; a hand loop drifts and a silent script lies.

**Name mutations by method and line.** The same text often appears in
another method; a mutation named by text alone gets applied, or
spot-checked, in the wrong place.

**A scripted loop must fail loudly.** For each mutant: apply the edit,
build, run only the tests that cover it, restore. Then:

- The edit must apply exactly once. A pattern that matches nothing or
  matches twice is an error, not a pass.
- Parse the runner's result explicitly. A result line the script cannot
  parse is "unknown", never "caught"; check the parser against both a
  passing and a failing run first.
- Restore in a `finally` (or trap), so an interrupted run leaves the source
  clean. Restoring the source does not restore the build output: rebuild
  after the loop, or the next run without a build tests the last mutant.
- Preserve the file's encoding, byte-order mark and line endings. Before
  committing, check `git diff --stat` for whole-file rewrites caused by
  the script rather than by the test.

**Make it resumable.** Keep the mutant list and an append-only result file
in a durable location outside the worktree and outside any session
scratch directory. Record one line per finished mutant, skip finished ones
on restart, and list the unrun mutants in the report, so another agent or
session can continue.

**A catch only counts while the suite is healthy.** A mutant "caught"
while setup or teardown was failing proves nothing; after any change to
fixtures or test setup, rerun the mutants.

**Account for every survivor.** Add a test that kills it, or give a
one-line reason: an equivalent mutant (say why the behavior cannot
differ), or a mutant that "fixes" a suspected bug, which a test could only
kill by pinning the bug.

**Report** a table: method and line, mutation, the test that failed, and
caught yes/no, plus totals. Whoever accepts the work reruns the suite and
mutates one line the report does not list; in practice that spot-check
keeps finding gaps the listed mutants missed.
