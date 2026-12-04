# Gap selection

**No coverage tool, but the goal is a number.** Stop and propose the
tooling as its own change instead of guessing the gaps.

**Rank, don't sweep.** When the report has per-method data, rank by
complexity times uncovered lines, not by file percentage. Then add the
methods production code actually calls, even at low complexity: the most
complex methods can sit in code nothing calls while the real path stays
uncovered.

**Check reachability before generating.** For each candidate, find its
callers from an entry point and its static or global dependencies (request
context, singletons, the filesystem). Dead code and code with no seam go
straight to the skip list; code that only runs against a real database is
integration work (out of scope), so skip it with that reason. If more than
half the candidates are unreachable, stop and report before generating.

**Set the target per method.** For a very large method (cyclomatic
complexity around 50 or more), aim at its main branches with a lower line
target, and report lines no input can reach as a coverage ceiling with the
reason rather than chasing them.
