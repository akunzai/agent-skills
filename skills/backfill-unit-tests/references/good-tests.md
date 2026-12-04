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

**Mock only at system boundaries** — external APIs, databases, time,
randomness, the filesystem. Never mock your own modules or anything you
control.

**One named rule per test.** Each test pins one business rule or boundary,
named in the test name or a comment. If you cannot name the rule, the test
is probably describing the implementation.

**Don't write tests that cannot fail usefully:**

- getters, setters, auto-properties, DTOs, or generated code;
- tests without an assertion, or that only assert "no exception" or "not
  null";
- tests whose only assertion is that a mock was called.
