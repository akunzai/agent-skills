# Suspected bugs

A backfilled test that expects the wrong behavior turns a bug into a
requirement. When generating a test reveals one:

- Report it with file:line, marked either "confirmed by a throwaway test"
  or "read in code only". A reader treats the two very differently.
- Hand the throwaway test back as a patch, not a commit, so whoever files
  the bug can rerun it; a discarded one leaves them able to claim only
  "read in code".
- If the user wants that branch covered anyway, the only acceptable form is
  a characterization test named `..._Observed` whose comment says it
  records today's behavior, not a rule, and may change when the bug is
  fixed.
- Before reporting or filing one, search the tracker for open and closed
  issues, by symptom and by code symbol, and read the matches' details, not
  only their titles; a tracker CLI often lists open issues only by default.
  If one matches, add the new evidence (file:line, the throwaway test) to it
  instead of filing a duplicate. Test workers often rediscover bugs that are
  already filed; only a full search shows which ones are new.
