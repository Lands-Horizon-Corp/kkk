# 0002. Deterministic simulation and entity model

- **Status:** accepted
- **Date:** 2026-12-22

## Context

Fighting games need exact frame data, replays, and (eventually) rollback netcode. Rollback requires saving/restoring the full game state every frame and re-simulating it identically on every machine.

## Decision

- **Package `src/sim`** is pure logic: no raylib, no I/O, no wall-clock time, no global mutable state, no random except a seeded RNG stored *inside* the state.
- **Fixed timestep** 60 Hz; sim advances by `step(state: ^Game_State, inputs: [2]Input)`.
- **All state is plain-old-data in one `Game_State` struct**: fixed-size arrays, no pointers, no slices, no dynamic arrays, no strings. Snapshot = struct copy (`snap := state`), restore = assign back.
- **Math is integer / fixed-point** (`Fixed` = `distinct i32`, 16.16) — no floats in sim, to guarantee cross-machine determinism.
- **Entities are indexed slots** in fixed arrays (2 fighters + small fixed pool of projectiles/effects). Cross-references use indices/handles, never pointers.
- Static data (move/frame data) is loaded once, immutable, and referenced by id from state.

## Consequences

- Rollback, replays, and training-mode rewind come almost free.
- Constrains how we write sim code (no `map`, no `[dynamic]`, no float). Enforced in review (`code-reviewer`) and tested via a determinism test (run N frames twice, compare bytes).
- Renderer interpolation/visuals may use floats, since they don't feed back into the sim.
