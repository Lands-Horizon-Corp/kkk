---
name: new-system
description: Scaffold a new game system (package + doc page + index entry). Use when adding a system like physics, inventory, AI, audio.
---

# New system: `<name>`

1. Read `docs/INDEX.md` and `docs/architecture.md`; confirm it doesn't overlap an existing system.
2. Create `src/<name>/<name>.odin` with `package <name>`, an `init`/`shutdown`/`update` shape as fits, and minimal public API.
3. Copy `docs/systems/_template.md` → `docs/systems/<name>.md`; fill purpose, API, data, interactions.
4. Add it to `docs/INDEX.md` under Systems and to the package list in `docs/architecture.md`.
5. If it needs a non-obvious choice (data layout, lib), write an ADR (skill: `adr`).
6. `odin check src/<name> -vet -strict-style`.
