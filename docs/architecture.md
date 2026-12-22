# Architecture

> Update whenever packages, data flow, or memory strategy change.

## Packages
| Package | Responsibility | May import |
|---|---|---|
| `src/sim` | Deterministic game logic (ADR 0002) | `core:` only (`core:testing` in tests) — never `vendor:`, never other src pkgs |
| `src/render` (planned) | Draws `Game_State` via raylib | `sim`, `vendor:raylib` |
| `src/game` | Entry, main loop, input polling, wiring | all |

## Main loop / data flow
poll input → build `Input` per player → `sim.step` at 60 Hz (accumulator) → render reads state (read-only).

## Memory model
- Default: arenas per lifetime (frame, level, game). Avoid per-object alloc.
- `context.allocator` / `context.temp_allocator` usage rules:

## Entity / data model
Single POD `Game_State`, fixed arrays, index handles. See ADR 0002.

## Platform layer
_(window, input, audio, file IO)_
