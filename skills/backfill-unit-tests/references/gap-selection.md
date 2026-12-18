# Gap selection

**No coverage tool, but the goal is a number.** Stop and propose the
tooling as its own change instead of guessing the gaps.

**Measure the number that is judged.** When the target is a CI figure,
first confirm a local report on the same commit matches it. A gap between
them is a tooling problem to fix before planning: a coverage collector can
silently drop an assembly on one platform, and every gap ranked from the
wrong report is ranked wrong.

**Rank, don't sweep.** When the report has per-method data, rank by
complexity times uncovered lines, not by file percentage. Then add the
methods production code actually calls, even at low complexity: the most
complex methods can sit in code nothing calls while the real path stays
uncovered.

**Check reachability before generating.** For each candidate, find its
callers from an entry point and its static or global dependencies (request
context, singletons, the filesystem). A caller counts only if it is built and
shipped: code whose only callers sit in a project outside the solution, or
one that does not build, is dead too. Dead code and code with no seam go
straight to the skip list; code that only runs against a real database is
integration work (out of scope), so skip it with that reason. If more than
half the candidates are unreachable, stop and report before generating.

**Set the target per method.** For a very large method (cyclomatic
complexity around 50 or more), aim at its main branches with a lower line
target, and report lines no input can reach as a coverage ceiling with the
reason rather than chasing them.
