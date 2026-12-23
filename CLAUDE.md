# Game Project (Odin)

Large **3D Tekken-style fighting game** in **Odin** (sokol rendering, fixed-point deterministic sim — ADR 0004/0005). This file is loaded every session — keep it short. Details live in `docs/`.

## Read order (token-saving)

1. `docs/INDEX.md` — map of all knowledge. Start here, open only what the task needs.
2. `docs/architecture.md` — module layout, data flow, engine rules.
3. `docs/decisions/` — ADRs; check before changing anything structural.
4. `docs/systems/<name>.md` — one page per game system (read only the relevant one).

Don't read whole `src/` to orient yourself. Use the docs, then grep/targeted reads.

**Platform priority:** macOS (arm64, Metal) first. Linux/Windows scripts exist but are unverified — don't spend effort on them until asked.

## Layout

- `src/` — Odin packages (one directory = one package). `src/main.odin` is the entry. **Code only: no tests in `src/`.**
- `tests/` — ALL tests: `tests/sim`, `tests/anim`, `tests/pace`, `tests/replay`, `tests/shots` (rule: tests live in /tests, never in src; see `docs/systems/tests.md`). `src/sim/testing.odin` and `src/anim/testing.odin` are the only test-support files in `src/`.
- `assets/` — art, audio, data files.
- `docs/` — knowledge base (GDD, architecture, systems, ADRs, journal).
- `.claude/agents/` — subagents. `.claude/skills/` — project skills.

## Build / run

Shortcuts: `make help` (setup, check, test, build, run, smoke, shaders, shots, version, lint, lint-fix). Odin is pinned in `.odin-version`; scripts refuse to run on a different version (bypass: `ODIN_SKIP_VERSION_CHECK=1`).
First time per machine: `python3 scripts/setup_deps.py` (macOS/Linux/Windows; see `docs/setup.md`).
Always build through the wrapper (adds sokol collection + linker flags):

- `python3 scripts/build.py check <dir>` (adds `-vet -strict-style`; add `-no-entry-point` for library pkgs like `src/sim`)
- `python3 scripts/build.py run <dir>` / `build` / `test <tests/sim|tests/anim|tests/pace|tests/replay|tests/shots>`; `make test`, `make test-cat CAT=<category>`, `make fuzz`; packages are importable as `game:sim` / `game:anim` / `game:pace` / `game:replay` (collection `game` = `src/`)
- `make shots ARGS="--preset walk_f --every 4 --count 12 --view side"` writes a headless PNG contact sheet of the rig to `build/shots/` (no window; `docs/systems/shots.md`)
- `python3 scripts/shaders.py` compiles `assets/shaders/*.glsl`
- Sanity check of the whole stack: `python3 scripts/build.py run tools/smoke`

## Rules

- Every roadmap phase follows `docs/phase-workflow.md` (plan, reuse audit, code, tests, simulate, iterate until smooth, close).
- Follow `.claude/skills/odin-conventions/SKILL.md` for code style.
- Every structural change → ADR in `docs/decisions/`. Every new/changed system → update its `docs/systems/` page.
- Markdown must pass `make lint` (auto-fix: `make lint-fix`; config `.markdownlint-cli2.jsonc`).
- End of each work session: append a dated entry to `docs/journal.md` (what changed, why, next steps).
- Delegate: use agents (see below) so the main context stays small.

## Agents

| Agent | Use for |
| --- | --- |
| `odin-engineer` | Implementing/refactoring Odin code |
| `game-designer` | Mechanics, balance, GDD, content specs |
| `code-reviewer` | Review diffs for bugs, memory, perf |
| `docs-keeper` | Sync docs, ADRs, journal with code reality |
| `researcher` | Read-only codebase/docs exploration, returns a summary |

## Skills

`odin-conventions` (our style), `odin-lang` (installed from 4fuu/odin-lang-skill — compiler/API lookup, version-aware), `new-system`, `adr`, `sync-docs`
Global: `graphify` (code map, run on `src/` once code exists), `find-skills`.
