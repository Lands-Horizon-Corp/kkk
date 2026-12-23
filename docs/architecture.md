# Architecture

> Update whenever packages, data flow, or memory strategy change.

## Packages

| Package | Responsibility | May import |
|---|---|---|
| `src/sim` | Deterministic game logic (ADR 0002/0005), fixed-point, no allocation; `testing.odin` = test support only | nothing — never `vendor:`/sokol, never other src pkgs |
| `src/anim` | Procedural humanoid rig: `pose_for(Fighter) -> Pose` (joints, planted feet, striking limb), pure function of sim state, two-bone IK, floats allowed, no sokol (ADR 0008, [systems/render.md](systems/render.md)) | `sim` |
| `src/replay` | Command pattern for input (ADR 0016): `Command`, `Recording`, `Player`, Tekken notation, `.kkkrec` text files. File I/O lives here, never in `sim` | `sim` |
| `src/shots` | Headless screenshots (ADR 0021, [systems/shots.md](systems/shots.md)): software rasterizer, PNG writer, contact sheets of `anim` poses; dev tooling used by `tools/shots` and `tests/shots`, floats allowed, no sokol | `sim`, `anim`, `replay` |
| `src/render` | Graybox rendering + HUD (sokol gfx/gl/debugtext); floats allowed only here; reads sim state read-only; draws the `anim` rig. See [systems/render.md](systems/render.md) | `sim`, `anim`, `pace`, sokol |
| `tests/{sim,anim,pace,replay,shots}` | ALL tests (ADR 0013, [systems/tests.md](systems/tests.md)); never in `src`. Import the code with `game:sim` / `game:anim` / `game:pace`, public API only | the package under test, `core:testing` |
| `src` (package main, `main.odin`) | Entry: sokol_app callbacks, 60 Hz accumulator, keyboard -> `sim.Input`, `-frames=N` / `-seconds=N` / `-play=<rec>`, tracking allocator | all |

Imports use the `game` collection (`-collection:game=src`, set by `scripts/common.py`) where code outside `src/` (the tests) needs a package; `src` packages import each other relatively.

Later (ADR 0004): glTF skeleton / skinning behind the same `anim.Pose`, audio (miniaudio), `assets/{models,moves,shaders}`.

## Main loop / data flow

`frame_cb`: dt = min(now - last, 0.1 s) -> `acc += dt` -> while `acc >= SIM_DT (1/60)`: sample keyboard to `[2]sim.Input` (key down state OR "pressed since last tick" latch, so sub-tick taps still register), `prev = game`, `sim.step` -> `render.draw(&game, &prev, alpha = acc/SIM_DT)` (interpolates positions) -> `free_all(temp_allocator)`.
Keys: P1 W/A/S/D + U/I/J/K, P2 arrows + numpad 7/8/4/5 (-> Button Up/Down/Left/Right, B1..B4). Esc quits. `-frames=N` requests quit after N rendered frames (smoke runs). Window 1280x720, high-dpi, 4x MSAA.

## Memory model

- Default: arenas per lifetime (frame, level, game). Avoid per-object alloc.
- Debug builds (`ODIN_DEBUG`, which `build.py build/run` sets): `main` installs a `mem.Tracking_Allocator` as `context.allocator`, stored in `app_ctx` and reused by every `proc "c"` callback; leaks are reported from `cleanup_cb` (macOS may never return from `sapp.run`). `context.temp_allocator` is freed once per frame.

## Entity / data model

Single POD `Game_State`, fixed arrays, index handles. See ADR 0002.

## Sim structure (state pattern)

Behaviour lives in a read-only `STATE_TABLE` (handlers `enter / exit / update / control / motion` per `Fighter_State`) OUTSIDE `Game_State`; every state change goes through `enter_state`; rule priority is ordered tables (`CANCEL_TABLE`, `INTERRUPT_TABLE`, `GROUND_RULES`). `step`: sanitize -> per fighter `read_input, cancel_table, interrupt_table, state_update, state_control` -> motion -> body push / wall -> combat resolve -> facing. Files, priority tables and how-tos: [systems/sim.md](systems/sim.md); reasoning: ADR 0007.

## Platform layer

sokol_app (Metal on macOS) for window/events/input; audio and file IO not yet.
