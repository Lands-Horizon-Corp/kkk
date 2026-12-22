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
- [movement](systems/movement.md) — target movement spec: states, double-tap rules, cancel chains, build status
- [movement-tests](systems/movement-tests.md) — categorized sim test suite (happy/sad/poison/chaos/integ/smoke/sync/zero + skill ladder), how to run, invariants, gaps
- [moveset](systems/moveset.md) — universal moves, combat rules, wake-up, archetype tuning (design only)
- [sim](systems/sim.md) — deterministic fixed-point 3D movement sim (walk, sidestep, dash, pushbox, arena); camera/input convention
- [render](systems/render.md) — graybox renderer (sgl/debugtext), camera, HUD, main loop/input wiring

## Decisions
- [0001 Rendering: raylib](decisions/0001-rendering-raylib.md) — superseded by 0004
- [0004 Rendering: sokol 3D](decisions/0004-rendering-sokol-3d.md) — accepted
- [0005 Sim math: fixed-point](decisions/0005-sim-math-float-vs-fixed.md) — accepted
- [0002 Deterministic sim & entity model](decisions/0002-deterministic-sim-entity-model.md) — accepted
- [0003 Memory strategy](decisions/0003-memory-strategy.md) — accepted
