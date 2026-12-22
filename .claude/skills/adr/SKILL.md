---
name: adr
description: Record an architecture decision. Use whenever a structural/tech choice is made (libs, data model, memory strategy, package boundaries).
---

# ADR

1. List `docs/decisions/`; next number = highest + 1 (4 digits).
2. Copy `docs/decisions/0000-template.md` → `docs/decisions/NNNN-kebab-title.md`; fill Context / Decision / Consequences. Keep under ~25 lines.
3. If it supersedes an earlier ADR, set that one's status to `superseded by NNNN`.
4. Add a line under Decisions in `docs/INDEX.md`.
