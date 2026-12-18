# Suspected bugs

A backfilled test that expects the wrong behavior turns a bug into a
requirement. When generating a test reveals one:

- Before calling it a bug, and above all a security bug, decide whether the
  behavior is intended. Data that is public by design (shown before sign-in,
  say) or deliberately global (not split per tenant) is not an isolation
  failure; say which reading you chose and why.
- Check that a user can reach it: trace the callers up to an entry point.
  A defect only unreachable or dead code can hit is a cleanup note in the
  report, not a bug to file.
- Report it with file:line, marked either "confirmed by a throwaway test"
  or "read in code only". A reader treats the two very differently.
- Hand the throwaway test back as a patch, not a commit, so whoever files
  the bug can rerun it; a discarded one leaves them able to claim only
  "read in code".
- If the user wants that branch covered anyway, use one of two forms. One is
  a characterization test named `..._Observed` whose comment says it
  records today's behavior, not a rule, and may change when the bug is
  fixed.
  The other, once the bug is filed, is a test that asserts the correct
  behavior and is skipped with the issue number in its reason: it cannot
  pass by accident, and removing the skip after the fix makes it the
  regression test. Until the issue exists, give the skip a placeholder
  reason that the filing step replaces; never leave a skip that cites
  nothing.
- Before reporting or filing one, search the tracker for open and closed
  issues, by symptom and by code symbol, and read the matches' details, not
  only their titles; a tracker CLI often lists open issues only by default.
  If one matches, add the new evidence (file:line, the throwaway test) to it
  instead of filing a duplicate. Test workers often rediscover bugs that are
  already filed; only a full search shows which ones are new.
