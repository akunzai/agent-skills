# agent-skills Developer Guidelines

This is a repository of reusable agent skills (Engineering, Memory, Media).

This project uses mise for the toolchain and task runner.

## Pointers

- When writing a skill or plugin, or matching shell and CI style, read `CONTRIBUTING.md`
- When writing a test, model it on `tests/agents-memory-storage.sh`
- When adding or renaming a skill, read `tests/skill-catalog-sync.sh`
- When filing or triaging an issue, read `docs/agents/issue-tracker.md`
- When opening a pull or merge request, read `docs/agents/pull-request.md`
- Before running or reporting verification, read `docs/agents/verification.md`
- When applying a triage role, read `docs/agents/triage-labels.md`
- Before exploring an area or naming a domain concept, read `docs/agents/domain.md` (it points to `GLOSSARY.md` and `docs/adr/`)
- When changing how a plugin loads or behaves under a specific runtime, read `docs/agents/harnesses.md`
- When changing a covered skill, read `docs/evals/waza.md`

