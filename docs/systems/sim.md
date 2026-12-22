# System: sim

- **Package:** `src/sim`
- **Status:** in progress
- **Owner doc updated:** 2026-12-22

## Purpose
Deterministic 60 Hz fighting-game core (ADR 0002/0003). Walk, jump, face opponent, stage clamp. No floats, no allocation, imports nothing.

## Public API
- `Fixed :: distinct i32` (16.16): `fixed_from_int`, `fixed_to_int`, `fixed_mul`, `fixed_div`, `fixed_abs`, `fixed_clamp`, `FIXED_ONE`
- `Button :: enum u8 {Left, Right, Up, Down, Light, Medium, Heavy}`; `Input :: bit_set[Button;u16]`
- `init :: proc(state: ^Game_State)`
- `step :: proc(state: ^Game_State, inputs: [2]Input)`
- `rng_next :: proc(s: ^Game_State) -> u32` (xorshift32)

## Data
`Game_State {frame, rng, fighters: [2]Fighter}`; `Fighter {pos_x,pos_y,vel_x,vel_y: Fixed, facing, health, state, state_frame}`. POD, every field 4 bytes (no padding), so whole-struct byte compare/hash is valid. Snapshot = `snap := state`. Tuning constants (`WALK_SPEED`, `JUMP_VELOCITY`, `GRAVITY`, `STAGE_HALF_WIDTH`) are in `sim.odin`; units are per frame.

## Interactions
`src/game` calls `init`/`step`. Per frame: update each fighter (input, physics, clamp), then both face opponent.

## Gotchas / TODO
- Check with `odin check src/sim -vet -strict-style -no-entry-point` (library package).
- Jump locks horizontal velocity at takeoff; no air control. Fighters can overlap (no pushbox yet).
- Add: crouch, attacks/frame data, hit/hurtboxes, hitstun, round logic.
- Tests: `odin test src/sim` (fixed math, determinism, snapshot/restore, movement, rng).
