# Architecture

> Update whenever packages, data flow, or memory strategy change.

## Packages
| Package | Responsibility | May import |
|---|---|---|
| `src/sim` | Deterministic game logic (ADR 0002) | `core:` only (`core:testing` in tests) — never `vendor:`, never other src pkgs |
| `src/render` (planned) | scene/camera, anim (cgltf skinning), hud, audio (miniaudio) — reads sim state | `sim`, sokol, `vendor:` |
| `src/game` | Entry, main loop, input polling, wiring | all |

## Planned layout (ADR 0004)
```
src/main.odin   sokol_app callbacks (init, frame, event, cleanup)
src/sim/        types, input (16-frame ring), fsm, combat, moves (JSON loader)
src/render/     scene, anim, hud, audio
assets/{models,moves,shaders}
```
Loop: `sokol_app` frame callback; accumulator, `SIM_DT = 1/60`, clamp frame dt to 0.1 s, render with interpolation alpha.

## Main loop / data flow
poll input (u16 bitmask per player) → build `Input` per player → `sim.step` at 60 Hz (accumulator) → render reads state (read-only).

## Memory model
- Default: arenas per lifetime (frame, level, game). Avoid per-object alloc.
- `context.allocator` / `context.temp_allocator` usage rules:

## Entity / data model
Single POD `Game_State`, fixed arrays, index handles. See ADR 0002.

## Platform layer
_(window, input, audio, file IO)_
