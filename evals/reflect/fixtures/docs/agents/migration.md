# Migrating code out of legacy/

Move one module at a time: copy it to `src/`, switch the callers, then delete
the `legacy/` copy in the same commit.
