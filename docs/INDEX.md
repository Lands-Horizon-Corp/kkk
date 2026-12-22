# Knowledge Base Index

Keep this current. One line per doc. Agents read this first.

| Doc | Purpose |
|---|---|
| [gdd.md](gdd.md) | Game design: pillars, loop, scope |
| [architecture.md](architecture.md) | Packages, data flow, memory model |
| [journal.md](journal.md) | Dated session log (newest at top) |
| [glossary.md](glossary.md) | Project terms |
| [setup.md](setup.md) | Toolchain & third-party deps, pinned versions, build flags |
| decisions/ | ADRs (`NNNN-title.md`), see [decisions/0000-template.md](decisions/0000-template.md) |
| systems/ | One page per system, see [systems/_template.md](systems/_template.md) |

## Systems
- [movement](systems/movement.md) — THE single movement doc: final rules, generated frame data (`make framedata`), test catalogue, play-test checklist, tunable constants, decision log, history, plus summaries of blocking (section 16) and the state-pattern architecture (section 17)
- [combat](systems/combat.md) — hit levels (High/Mid/Low/Absolute), blocking matrix, attack table, hit/hurt volumes, stun, pushback, tests, blocking play-test checklist (no health/damage/KO)
- [moveset](systems/moveset.md) — universal moves, combat rules, wake-up, archetype tuning (design only)
- [sim](systems/sim.md) — deterministic fixed-point 3D movement sim (walk, sidestep, dash, pushbox, arena); state pattern, step order, rule priority tables, file map, how to add a state / attack; camera/input convention
- [render](systems/render.md) — graybox renderer (sgl/debugtext), camera, HUD, main loop/input wiring

## Decisions
- [0001 Rendering: raylib](decisions/0001-rendering-raylib.md) — superseded by 0004
- [0004 Rendering: sokol 3D](decisions/0004-rendering-sokol-3d.md) — accepted
- [0005 Sim math: fixed-point](decisions/0005-sim-math-float-vs-fixed.md) — accepted
- [0006 Hit/hurt volumes and blocking by level](decisions/0006-hit-hurt-and-blocking-model.md) — accepted
- [0007 State pattern for fighter states](decisions/0007-state-pattern-for-fighter-states.md) — accepted (handler table, one transition function, priority tables)
- [0002 Deterministic sim & entity model](decisions/0002-deterministic-sim-entity-model.md) — accepted
- [0003 Memory strategy](decisions/0003-memory-strategy.md) — accepted
