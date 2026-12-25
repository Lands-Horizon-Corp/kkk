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

- [movement](systems/movement.md) — THE single source of truth for all non-attack movement and the ground game (47 states; section 21 smooth transitions + the 47-state compatibility checklist, section 19 crouch movement, 20 getting up / rolls / tech rolls with the full input table, 22 back-turned / landing / full crouch + rise window / wall slide / sidewalk ease-out / crouch-dash chain): rules, generated frame data (`make framedata`), test catalogue, play-test checklist, tunable constants (value + file:line), decision log, history; section 21 points to the last queued item (smooth, fast, compatible transitions)
- [transitions](systems/transitions.md) — GENERATED matrix of every state x every input class (P1 / P2): target, kind (cancel / buffer / ignore), latency, flags (`make transitions`; the rules and the checklist are movement.md section 21)
- [phase-workflow](phase-workflow.md) — the loop every phase follows: plan, reuse audit, code, tests, simulate, feel check (iterate until smooth), close
- [framedata](systems/framedata.md) — GENERATED attack frame data of every row 1..53 (startup, active, recovery, block / hit / CH, levels, crush, homing, links, source), the Jin deviation table and the punish-floor audit (`make framedata`, ADR 0033)
- [input-latency](systems/input-latency.md) — GENERATED per state: attack / jump / dash first accepting step, buffer and lost press steps, the 7 lost-press cases, the input-spacing rule; pinned to the sim by the `p5` tests (`make latency`, ADR 0033)
- [roadmap](roadmap.md) — Phases 0-13 master checklist for attacks, defence, throws, juggles, walls, match loop and comeback systems, with what is built and the decisions needed first
- [transitions-attacks](systems/transitions-attacks.md) — GENERATED attack <-> movement audit (attack-in per state, attack-out per row and phase, stun exits, string link windows; `make transitions`, ADR 0022)
- [shots](systems/shots.md) — headless screenshots: `make shots` runs the real sim from a script or preset and writes a contact sheet PNG of the rig poses with a software rasterizer (no window / GPU), plus a text sidecar; not the sokol look (ADR 0021)
- [replay](systems/replay.md) — command pattern for input: recorder, replay, `.kkkrec` text file in Tekken notation, F6 record / F7 replay (ADR 0016), `-play=` real-loop check (ADR 0029)
- [tests](systems/tests.md) — test layout (795 tests): ALL tests live in `/tests` (never in `src`), helpers, `testing.odin` support files, how to run categories
- [combat](systems/combat.md) — hit levels (High/Mid/Low/Absolute), blocking matrix, `Move_Def` attack table = command table (button + direction, Phase 1 hand moves and string links), frame advantage, counter-hit, hit/hurt volumes, stun, pushback, tests, blocking and hand-move play-test checklists (no health/damage/KO)
- [moveset](systems/moveset.md) — universal moves, combat rules, wake-up, archetype tuning (design spec; Phase 1 hands built, see combat.md)
- [sim](systems/sim.md) — deterministic fixed-point 3D movement sim (walk, sidestep, dash, pushbox, arena); state pattern, step order, rule priority tables, file map, how to add a state / attack; camera/input convention
- [grounded](systems/grounded.md) — knockdown spec and geometry, frame data of the loop, invulnerability, debug keys 1-5 (the getting-up input table is in movement.md section 20)
- [facing](systems/facing.md) — facing and realignment BUILT (no auto-tracking while idle; the mover keeps facing the opponent)
- [render](systems/render.md) — renderer (sgl/debugtext), camera, HUD, main loop/input wiring, procedural humanoid rig (`src/anim`), keys F1-F5, wake poses, state label

## Decisions

- [0033 Attack verification gate](decisions/0033-attack-verification-gate.md) — accepted (Phase 5: `make gate`, framedata page + Jin deviation allow-list, punish-floor audit, input-latency page pinned to the State enum, category p5, hitstop options left to the user; no sim change, goldens unchanged)
- [0035 Pushback feel](decisions/0035-pushback-feel.md) — accepted (eased slide, block pushback shared with the attacker, wall remainder, `push_pct` / `block_split`, switch `PUSHBACK_FEEL`, golden proof)
- [0034 Stance attacks, 48-tick ring](decisions/0034-stance-attacks-hist48.md) — accepted (Phase 6a: `input_hist48`, `Unbufferable` + `free_mark`, rows 54..57 WS / FC, Rising attack, golden proof)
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
- [0014 Back-turned stance, landing, rise window, wall slide, sidewalk ease-out, crouch-dash chain](decisions/0014-back-turned-landing-rise-wall-slide.md) — accepted (5 new states, hysteresis, reverses the "no behind-the-back rules" decision, crouch-posture counter in `hold_age`, 3 goldens changed with per-frame proof)
- [0018 Opposite cardinals are neutral at the input boundary](decisions/0018-opposite-cardinals-neutral.md) — accepted (`canonical_input` in `step`, recordings store the canonical pad, `kkk-rec 2`, `GOLDEN_COMBAT_HASH` re-proved, supersedes ADR 0016's raw-pad rule)
- [0019 Hand moves: command table, directional singles, string links](decisions/0019-hand-moves.md) — accepted (the move table is the command table, direction on the press-edge frame, string links with data windows, `Launches_On_CH` declared, `source` tags, goldens `GOLDEN_HASH_900` and `GOLDEN_COMBAT_HASH` re-proved)
- [0020 Movement animation audit](decisions/0020-movement-animation-audit.md) — accepted (render-side Blender: 2 to 4 frame ease at state changes, gait phase from measured travel, crouch punch posture, 16 real-sim `test_move_*` tests; sim untouched)
- [0024 Hand and foot strings](decisions/0024-hand-foot-strings.md) — accepted (Phase 3: rows 33..47, `Move_Def.extra` branch list, specificity > `prio` > slot, `branch_gap` data, `p3` tests, goldens unchanged)
- [0025 The Tekken crouch pose](decisions/0025-crouch-pose.md) — accepted (render only: squat with both feet planted, d+ moves from it, b+3 / b+4 back-sway, d+3,3 no pop; sim and goldens unchanged)
- [0030 Recording smoothness audit](decisions/0030-recording-smoothness-audit.md) — accepted (`src/smooth` + `make smooth`: 4 recordings measured per tick on sim and anim, signed gait travel, Air_Hit / roll planted flags fixed, relaxed limits for rolls / impact snap / skid documented, `tests/anim/smooth_test.odin`)
- [0029 Real-loop replay check and the unattended quit](decisions/0029-real-loop-replay-check.md) — accepted (`-play=<rec>` prints HASH / FINAL, `tools/replayhash` headless twin, `make realloop`, 4 committed recordings, `-seconds=` watchdog because a hidden window stops sokol frame callbacks)
- [0028 Chords and the press resolver](decisions/0028-chords.md) — accepted (`1+2` `f+1+2` `d/f+1+2` `b+1+2` `3+4` `d+3+4`, 2 f window, chord replaces the single in startup, reserved pairs 1+3 / 2+4 / 1+4 / 2+3 inert, `GOLDEN_COMBAT_HASH` moved with per-frame proof)
- [0027 Crush windows vs shallow poses](decisions/0027-crush-windows-vs-shallow-poses.md) — accepted (every Low crushes highs for the frames its squat is visible, windows measured from the pose; d+1 / d/b+2 / d/f+ are shallow half-squats and stay hittable; goldens unchanged)
- [0031 Control feel](decisions/0031-control-feel-buffered-movement-crouch-start-clean-cancel.md) — accepted (buffered movement 8 f, held-crouch hurt cylinder, clean reserved-chord cancel; category ctrl, 23 tests; goldens moved with proof)
- [0026 Cross-phase coverage](decisions/0026-cross-phase-coverage.md) — accepted (tests only: 15 Phase 3 string families in the combination fuzz, category xphase for Phases 1 to 3 together, 7 seq_xphase sheets)
- [0023 Leg moves](decisions/0023-leg-moves.md) — accepted (Phase 2: rows 3/4 real, ids 20..32, homing `track_left/right`, high crush window, forced crouch in `block_stance`, graybox Absolute at `d/b+3`, `p2` tests, `GOLDEN_COMBAT_HASH` moved with a per-frame proof)
- [0022 Attack <-> movement transitions](decisions/0022-attack-movement-transitions.md) — accepted (audit extension, Run / Guard / Sidewalk attack, stance-key gating, `trans2` + combination fuzz, rig smoothing, 16 screenshot sequences, two golden hashes moved with a per-frame proof)
- [0021 Headless screenshots](decisions/0021-headless-shots.md) — accepted (`src/shots` software rasterizer + `tools/shots` CLI, script in / PNG contact sheet out, read-only over sim and anim)
- [0017 Move_Def, frame advantage, counter-hit](decisions/0017-move-def-and-counter-hit.md) — accepted (data-only `Move_Def`, `block_stance` carries the CH mark, no layout change, stun exit through `recover_free` since 2026-12-23: held b after a stun = Guard, `GOLDEN_HASH_900` re-proved)
- [0016 Command pattern: recorder, replay, notation](decisions/0016-command-pattern-replay.md) — accepted (`src/replay`, commands = pad changes, text format, sim untouched)
- [0015 Smooth, fast, compatible transitions](decisions/0015-smooth-transitions.md) — accepted (one recovery helper, 18 buffered `(buf)` rows, Guard cancel from frame 4, held-Up Landing cancel, audit tool, `trans` tests, golden hashes moved with a per-frame proof)
- [0002 Deterministic sim & entity model](decisions/0002-deterministic-sim-entity-model.md) — accepted
- [0003 Memory strategy](decisions/0003-memory-strategy.md) — accepted
