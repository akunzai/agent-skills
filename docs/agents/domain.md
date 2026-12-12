# Domain Docs

How to use this repo's domain documentation when exploring or naming things.

## Read before exploring an area

- **`GLOSSARY.md`** at the repo root: the project's terms.
- **`docs/adr/`**: read the ADRs that touch the area you are about to change.

The `/domain-modeling` skill adds to both when a term or decision gets
resolved; do not create entries upfront.

## Use the glossary's vocabulary

When your output names a domain concept (an issue title, a refactor proposal,
a hypothesis, a test name), use the term as `GLOSSARY.md` defines it. Don't
drift to synonyms the glossary explicitly avoids.

If the concept you need isn't in the glossary yet, either you're inventing
language the project doesn't use (reconsider) or there's a real gap (note it
for `/domain-modeling`).

## Flag ADR conflicts

If your output contradicts an existing ADR, say so explicitly, naming the ADR
and why it is worth reopening, rather than silently overriding it.
