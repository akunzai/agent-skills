# Good Unit Tests

Test through public interfaces, not implementation details. A test that
breaks on refactor without any behavior change is coupled to
implementation — mocking internal collaborators, asserting on call
counts/order, or reaching into private state.

**No tautological assertions.** The expected value must come from an
independent source — a known-good literal, a worked example — never
recomputed the way the code computes it. `expect(add(a, b)).toBe(a + b)`
passes by construction and proves nothing; `expect(add(2, 3)).toBe(5)` does.
The mutation-lite gate in the main workflow exists to catch this class of
test if one slips through.

**A literal the code shares may be a contract.** Before dropping an
assertion as "copied from the implementation", search for other code that
reads the same string or value. If something consumes it (a caller that
matches on an error message, say), it is a contract: keep the assertion,
loosen it to what the consumer relies on (contains, case-insensitive), and
name the consumer in a comment.

**Properties where the project already has a library.** With fast-check,
Hypothesis, proptest, FsCheck, or the like already a dependency, pin a rule
that holds for every input as a property rather than a few examples:
round-trip (decode of encode returns the original), idempotency (applying
twice equals once), an invariant (a balance never goes negative), or
equivalence (an optimized or new implementation agrees with the reference
one the repo still carries). Generated inputs do not share the bias of
hand-picked ones, which is the bias a backfill most risks. Without such a
library, write examples; adding one is the user's dependency decision.

**Mock only at system boundaries** — external APIs, databases, time,
randomness, the filesystem. Never mock your own modules or anything you
control.

**A disabled guard needs its own tests.** When the test harness switches
off a cross-cutting check (authorization, tenancy, validation) to reach the
code behind it, coverage rises while nothing proves the check exists. Add a
table test with the guard on that denies every caller and asserts each
write entry point is rejected before any side effect; one such table has
exposed an endpoint that never checked permissions.

**No credential-shaped literals in fixtures.** A secret scanner reads test
sources too; `Password = "Secret123"` fails the pipeline after every local
gate passed. Use named constants or identifiers.

**One named rule per test.** Each test pins one business rule or boundary,
named in the test name or a comment. If you cannot name the rule, the test
is probably describing the implementation.

**Don't write tests that cannot fail usefully:**

- getters, setters, auto-properties, DTOs, or generated code;
- tests without an assertion, or that only assert "no exception" or "not
  null";
- tests whose only assertion is that a mock was called.
