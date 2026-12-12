# Reflect gates

## A lesson is worth an enforcer only if it passes ALL

| Gate | Test |
|---|---|
| **Recurring** | A concrete next victim: who repeats it, in which file, on what change |
| **Non-derivable** | Reading the source, config, or docs would not have prevented it |
| **Durable** | It constrains a decision across sessions, not one bug |
| **Concise** | As prose, it fits in two bullet points |

Tag a doc entry with the version, OS, or env flag it depends on (e.g.
`[Vite 5.x]`), so **Obsolete** below can prune it.

## Reject outright

- A debugging transcript ("first I tried X…")
- A one-off workaround for a single bug
- Anything the fix in hand already made impossible
- Facts already in a manifest, config, or the tree
- Numbers that drift (counts, percentages, timestamps)

## Prune an existing entry when ANY applies

- **Obsolete**: the tool or library is past the version it was about.
- **Enforced**: a check, lint, or type now catches it.
- **Duplicate**: the same meaning lives in another file; merge them.
- **Transcript**: it records a debugging story, not a rule.
