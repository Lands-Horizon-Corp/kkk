# Game Project (Odin)

Large game written in **Odin**. This file is loaded every session — keep it short. Details live in `docs/`.

## Read order (token-saving)

1. `docs/INDEX.md` — map of all knowledge. Start here, open only what the task needs.
2. `docs/architecture.md` — module layout, data flow, engine rules.
3. `docs/decisions/` — ADRs; check before changing anything structural.
4. `docs/systems/<name>.md` — one page per game system (read only the relevant one).

Don't read whole `src/` to orient yourself. Use the docs, then grep/targeted reads.

## Layout

- `src/` — Odin packages (one directory = one package). `src/game` is the entry.
- `assets/` — art, audio, data files.
- `docs/` — knowledge base (GDD, architecture, systems, ADRs, journal).
- `.claude/agents/` — subagents. `.claude/skills/` — project skills.

## Build / run

- `odin build src/game -out:bin/game -debug`
- `odin run src/game -out:bin/game -debug`
- `odin check src/game -vet -strict-style` (run before finishing any code task)
- Library packages (no `main`, e.g. `src/sim`): add `-no-entry-point` to `odin check`
- `odin test src/<pkg>` for tests

## Rules

- Follow `.claude/skills/odin-conventions/SKILL.md` for code style.
- Every structural change → ADR in `docs/decisions/`. Every new/changed system → update its `docs/systems/` page.
- End of each work session: append a dated entry to `docs/journal.md` (what changed, why, next steps).
- Delegate: use agents (see below) so the main context stays small.

## Agents

| Agent | Use for |
| --- | --- |
| `odin-engineer` | Implementing/refactoring Odin code |
| `game-designer` | Mechanics, balance, GDD, content specs |
| `code-reviewer` | Review diffs for bugs, memory, perf |
| `docs-keeper` | Sync docs/ADRs/journal with code reality |
| `researcher` | Read-only codebase/docs exploration, returns a summary |

## Skills

`odin-conventions` (our style), `odin-lang` (installed from 4fuu/odin-lang-skill — compiler/API lookup, version-aware), `new-system`, `adr`, `sync-docs`
Global: `graphify` (code map, run on `src/` once code exists), `find-skills`.
