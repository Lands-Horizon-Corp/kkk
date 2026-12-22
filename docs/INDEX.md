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
- [movement](systems/movement.md) — THE single source of truth for all non-attack movement and the ground game (42 states; section 19 crouch movement, 20 getting up / rolls / tech rolls with the full input table): rules, generated frame data (`make framedata`), test catalogue, play-test checklist, tunable constants (value + file:line), decision log, history; section 21 points to the last queued item (smooth, fast, compatible transitions)
- [movement-next](systems/movement-next.md) — QUEUED, not built: back-turned stance, landing recovery, crouch-rise buffer, wall slide, crouch-dash chaining; last: smooth, fast, compatible transitions between all movement states (competitive feel, transition audit)
- [tests](systems/tests.md) — test layout: ALL tests live in `/tests` (never in `src`), helpers, `testing.odin` support files, how to run categories
- [combat](systems/combat.md) — hit levels (High/Mid/Low/Absolute), blocking matrix, attack table, hit/hurt volumes, stun, pushback, tests, blocking play-test checklist (no health/damage/KO)
- [moveset](systems/moveset.md) — universal moves, combat rules, wake-up, archetype tuning (design only)
- [sim](systems/sim.md) — deterministic fixed-point 3D movement sim (walk, sidestep, dash, pushbox, arena); state pattern, step order, rule priority tables, file map, how to add a state / attack; camera/input convention
- [grounded](systems/grounded.md) — knockdown spec and geometry, frame data of the loop, invulnerability, debug keys 1-5 (the getting-up input table is in movement.md section 20)
- [facing](systems/facing.md) — facing and realignment BUILT (no auto-tracking while idle; the mover keeps facing the opponent)
- [render](systems/render.md) — renderer (sgl/debugtext), camera, HUD, main loop/input wiring, procedural humanoid rig (`src/anim`), keys F1-F5, wake poses, state label

## Decisions
- [0001 Rendering: raylib](decisions/0001-rendering-raylib.md) — superseded by 0004
- [0004 Rendering: sokol 3D](decisions/0004-rendering-sokol-3d.md) — accepted
- [0005 Sim math: fixed-point](decisions/0005-sim-math-float-vs-fixed.md) — accepted
- [0006 Hit/hurt volumes and blocking by level](decisions/0006-hit-hurt-and-blocking-model.md) — accepted
- [0007 State pattern for fighter states](decisions/0007-state-pattern-for-fighter-states.md) — accepted (handler table, one transition function, priority tables)
- [0008 Procedural humanoid rig](decisions/0008-procedural-humanoid-rig.md) — accepted (render-only IK stick figure, pure function of sim state, hands/feet visible)
- [0009 Knockdown and grounded states](decisions/0009-knockdown-and-grounded-states.md) — accepted (Absolute knocks down, 7 lockout states, `kd_orient` / `kd_stay`, debug harness)
- [0010 Wakeup, rolls, tech rolls](decisions/0010-wakeup-rolls-and-tech-rolls.md) — accepted (13 states, `WAKE_RULES`, tech window, geometry invulnerability, no new field; the pending buffer was removed by 0012)
- [0011 Facing and realignment](decisions/0011-facing-and-realignment.md) — accepted (instant snap, mover keeps facing, golden hashes changed with differential proof)
- [0012 Rolling on the ground (tap = one roll, double tap = two), crouch movement, quickstand](decisions/0012-roll-chaining-and-crouch-movement.md) — accepted (tap = one roll, double tap = two via `kd_stay` + `hold_age`, hold never chains, supersedes the 0010 pending buffer, `d/f` crouch walk, crouch dash, goldens changed with differential proof)
- [0013 Tests live in /tests](decisions/0013-tests-live-in-tests-folder.md) — accepted (`game:` collection, `testing.odin` wrappers, `prelude.odin` aliases, no gameplay change)
- [0002 Deterministic sim & entity model](decisions/0002-deterministic-sim-entity-model.md) — accepted
- [0003 Memory strategy](decisions/0003-memory-strategy.md) — accepted
