> NOTE 2026-12-22: written for a 2D prototype that was deleted. The game is now 3D (ADR 0004) and float/fixed is undecided (ADR 0005). Conventions still valid if fixed-point is chosen.

# System: sim

- **Package:** `src/sim`
- **Status:** design only — code removed 2026-12-22 (to be rewritten later); conventions below still apply
- **Owner doc updated:** 2026-12-22

## Purpose

Deterministic 60 Hz fighting-game core (ADR 0002/0003). Walk, jump, face opponent, stage clamp. No floats, no allocation, imports nothing.

## Public API

- `Fixed :: distinct i32` (16.16): `fixed_from_int`, `fixed_to_int`, `fixed_mul`, `fixed_div`, `fixed_abs`, `fixed_clamp`, `FIXED_ONE`
- `Button :: enum u8 {Left, Right, Up, Down, Light, Medium, Heavy}`; `Input :: bit_set[Button;u16]`
- `init :: proc(state: ^Game_State)`
- `step :: proc(state: ^Game_State, inputs: [2]Input)`
- `rng_next :: proc(s: ^Game_State) -> u32` (xorshift32; state 0 is treated as `RNG_DEFAULT_SEED`)
- `state_hash :: proc(s: ^Game_State) -> u64` (FNV-1a over raw bytes)

## Data

`Game_State {frame, rng, fighters: [2]Fighter}`; `Fighter {pos_x,pos_y,vel_x,vel_y: Fixed, facing, health, state, state_frame}`. POD, every field 4 bytes (no padding), so whole-struct byte compare/hash is valid. Snapshot = `snap := state`. Tuning constants (`WALK_SPEED`, `JUMP_VELOCITY`, `GRAVITY`, `STAGE_HALF_WIDTH`) are in `sim.odin`; units are per frame.

## Conventions

- Fixed math: `fixed_mul` and `fixed_div` both round toward zero (symmetric for negatives); `fixed_to_int` floors. Results saturate to i32 (`FIXED_MAX`/`FIXED_MIN`), never wrap. `fixed_div` by 0 gives max/min by sign of `a` (0 if `a==0`). `fixed_abs(min)` = max. `fixed_from_int` saturates to [-32768, 32767].
- `state_frame` = frames elapsed since entering the state; the first frame in a new state reads 0.
- SOCD: Left+Right held together = neutral (no movement).
- `#assert(size_of(Fighter)==32)` and `size_of(Game_State)==72` guard the no-padding requirement for hashing/compare.
- Golden hash test (`GOLDEN_HASH_600` in `sim_test.odin`) must only change deliberately with sim behavior/layout changes.

## Interactions

`src/game` calls `init`/`step`. Per frame: update each fighter (input, physics, clamp), then both face opponent.

## Gotchas / TODO

- Check with `odin check src/sim -vet -strict-style -no-entry-point` (library package).
- Jump locks horizontal velocity at takeoff; no air control. Fighters can overlap (no pushbox yet).
- Future: when deserializing inputs (replay/netcode), mask to 7 bits (valid `Button`s) before building an `Input`.
- ADR 0003 items (arenas, tracking allocator) are pending for the raylib main loop in `src/game`.
- Add: crouch, attacks/frame data, hit/hurtboxes, hitstun, round logic.
- Tests: `odin test src/sim` (fixed math incl. negatives/saturation, determinism, golden hash, state_frame, snapshot/restore, movement, rng).
