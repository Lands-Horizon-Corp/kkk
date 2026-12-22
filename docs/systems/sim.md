# System: sim

- **Package:** `src/sim` (files: `fixed.odin`, `sim.odin`, `sim_test.odin`)
- **Status:** movement graybox (walk/dash/sidestep/sidewalk/crouch/jump) implemented and tested; attacks/hitboxes/input buffer not yet
- **Owner doc updated:** 2026-12-22

## Purpose

Deterministic 60 Hz fighting-game core (ADR 0002/0003/0005): 3D ground-plane movement in fixed-point. No floats, no allocation, imports nothing. All procs `proc "contextless"`.

## Public API

- `Fixed :: distinct i32` (16.16): `fixed_from_int`, `fixed_to_int` (floors), `fixed_mul`, `fixed_div`, `fixed_neg`, `fixed_abs`, `fixed_clamp`, `FIXED_ONE/MAX/MIN`
- `Vec2 {x, z: Fixed}`: `vec2_add/sub/neg/scale/perp/length/normalize`; `isqrt(u64) -> u64` (floor)
- `Button :: enum u8 {Up, Down, Left, Right, B1(LP), B2(RP), B3(LK), B4(RK)}`; `Input :: bit_set[Button;u16]`
- `init(^Game_State)`, `step(^Game_State, [2]Input)`, `rng_next` (xorshift32), `state_hash` (FNV-1a over raw bytes)

## Data

`Game_State {frame u32, rng u32, fighters [2]Fighter}` = 128 bytes. `Fighter` = 60 bytes: `pos Vec2` (x,z), `y` (height, 0 = grounded), `face Vec2` (unit vector toward opponent), `state Fighter_State` (i32 enum: Neutral, Walk_F, Walk_B, Sidestep, Sidewalk, Dash_F, Run, Backdash, Crouch, Pre_Jump, Jump), `state_frame` (frames since entry; entry frame reads 0; saturates at `STATE_FRAME_CAP` = 100000), `health`, `tap_dir`, `tap_timer` (double-tap tracker), `prev_input` (u32 of last Input bits), `side_dir` (+1 Up / -1 Down), `vy` (vertical speed, Jump only), `jump_d` (Vec2 horizontal velocity locked at takeoff). All fields 4 bytes, no padding (`#assert`ed), so byte hash/compare and `snap := state` are valid.

## Coordinate / camera / input convention (render and input must match)

- World ground plane is (x, z); 1.0 = 1 meter. **+x = camera-right, +z = into the screen (away from camera).** Camera looks along +z with x to the right. `y` is up.
- P1 starts at x = -2 (camera-left), P2 at x = +2. No side switching in the graybox (P1 stays left unless they orbit past each other, which the orbit design does not allow).
- Inputs are screen-relative as polled: Left/Right/Up/Down.
  - **Forward**: P1 = Right, P2 = Left. **Back** = opposite.
  - **Up = jump** (double-tap = sidestep into the screen, +z background); **Down = crouch** (double-tap = sidestep toward the camera, -z). Both players use the same z sign (axis = `perp(P1.face)`, with P1.face = normalize(P2-P1) = (1,0) at start; perp(x,z) = (-z,x)).
- `face` = normalize(opponent - self), recomputed at end of every step. P2.face is exactly -P1.face.
- SOCD: Left+Right = neither, Up+Down = neither.
- `step` masks raw input to the 8 defined buttons first (junk bits never reach `prev_input`/hash).

## Movement rules

- **Press edges** come from the RAW newly-pressed button (`inp - prev_input`) AND the post-SOCD direction being active. So hold R, tap L, release L re-exposes R with no raw edge: no phantom dash/tap. Same for Up/Down.
- Double-tap (shared `tap_dir`/`tap_timer`, one direction tracked at a time): second press edge of the same direction within `DOUBLE_TAP_WINDOW` (inclusive, press-to-press). Fwd -> Dash_F, back -> Backdash, Up/Down -> Sidestep. Single taps/holds never dash or sidestep.
- Dashes start only from Neutral/Walk (Dash_F) or Neutral/Walk/Run (Backdash); not from Crouch/Sidewalk/jump states. Dash_F/Backdash: fixed duration, no cancel. After Dash_F, forward held -> Run, else Neutral.
- **Crouch**: level-triggered. Down held from a free ground state (Neutral/Walk/Run) -> Crouch; no movement, walking and dashing disabled; release -> Neutral (and normal walk logic the same frame). Hurtbox lowering is future.
- **Jump**: an Up press edge from a free ground state -> `Pre_Jump` (grounded, `PREJUMP_FRAMES`). A second Up press edge while in Pre_Jump (including the last pre-jump frame; checked before takeoff) cancels into Sidestep +z and no jump happens. Otherwise at takeoff the fighter enters `Jump` with `vy = JUMP_VY`; horizontal velocity is captured from what is held that frame (fwd = `face * JUMP_F_SPEED`, back = `-face * JUMP_B_SPEED`, none = straight up) and stays locked (world vector). No air control/actions. Each frame: `y += vy; vy -= GRAVITY`; `y <= 0` -> land (y=0), Neutral, ground logic applies the same frame. Holding Up never bunny-hops (needs a fresh edge). Pre_Jump/Jump ignore walking.
- **Double-tap Down**: first Down edge crouches immediately (level logic); a second Down edge within the window cancels into Sidestep -z.
- **Sidestep**: `SIDESTEP_FRAMES`, completes even if released. At the end, any held vertical direction (same or opposite) -> Sidewalk in that direction, else Neutral.
- **Sidewalk rule (B2)**: only reached from Sidestep expiry. While in Sidewalk the currently held vertical direction (Up or Down, no fresh edge needed) sets `side_dir`, so reversing switches the orbit without dropping to Neutral; releasing both -> Neutral (then walk/crouch logic same frame). Sidewalk cannot start from plain Neutral/Crouch with a held key.
- Sidestep/Sidewalk **orbit**: all displacement is computed from pre-step positions; the moved point is re-projected onto the circle around the opponent's pre-step position with the pre-step radius (normalize * radius). Distance stays constant (drift < 1/16 over 60 frames of sidewalk), no float trig.
- **Airborne pushbox rule**: the pushbox is purely horizontal; `y` is ignored. A jumper cannot pass through or land inside the opponent (they push each other like walkers), so no crossovers and no landing pops, and `face` never flips. Revisit when attacks/air hitboxes exist.
- Resolution order per step: update fighters -> displacement from old positions (symmetric, order independent) -> pushbox separation (half each, rounded up) -> arena clamp -> if the wall re-created overlap, move only the fighter nearer the center -> clamp again. Overlap can in theory remain by a few raw units in glancing wall cases (tests allow 1/256).
- Arena: circle of `ARENA_RADIUS` around origin; clamp = normalize * radius (can exceed by ~1-2 raw units).

## Tuning (`Movement_Tuning` section of `sim.odin`, placeholders, per frame)

| Constant | Value |
|---|---|
| `WALK_F_SPEED` / `WALK_B_SPEED` | 0.045 / 0.035 |
| `SIDESTEP_FRAMES` / `SIDESTEP_DISTANCE` | 20 / 1.0 (speed = dist/frames) |
| `SIDEWALK_SPEED` | 0.030 |
| `DASH_FRAMES` / `DASH_SPEED` | 16 / 0.120 |
| `BACKDASH_FRAMES` / `BACKDASH_SPEED` | 18 / 0.090 |
| `RUN_SPEED` | 0.100 |
| `DOUBLE_TAP_WINDOW` | 12 frames |
| `PUSHBOX_RADIUS` / `ARENA_RADIUS` | 0.4 / 8.0 |
| `START_X` / `START_HEALTH` | 2.0 / 100 |
| `PREJUMP_FRAMES` | 6 (double-tap Up gap must be 2..6 frames: press, >=1 frame released, press) |
| `JUMP_VY` / `GRAVITY` | 0.120 / 0.006 per frame (apex ~1.2 m, ~40 frames air) |
| `JUMP_F_SPEED` / `JUMP_B_SPEED` | = `WALK_F_SPEED` / `WALK_B_SPEED` |
| `STATE_FRAME_CAP` | 100000 |

Constants are integer const expressions (`FIXED_ONE * 45 / 1000`); no float literals.

## Conventions

- `fixed_mul`/`fixed_div` round toward zero (symmetric for negatives) and saturate to i32; `fixed_div` by 0 gives max/min by sign of `a` (0 if `a==0`). `fixed_abs(min)` = max. `vec2_length` saturates; `vec2_normalize(0)` = 0.
- Symmetry is a tested invariant: mirrored inputs give mirrored positions (`p2.x == -p1.x`, same z), which depends on the rounding convention.
- Golden hash `GOLDEN_HASH_900` in `sim_test.odin` (900-frame script) changes only deliberately with sim behavior/layout changes. Current: `0xd8aaadd338e18a2a` (changed when jump/crouch/sidestep controls, new Fighter fields and the new script prefix landed).
- `step` masks inputs itself, so replays/netcode may pass raw bits.

## Interactions

`src/game` calls `init`/`step`; render reads `Game_State` read-only. No `Input` history buffer yet (planned 16-frame ring, see GDD build order step 2).

## Gotchas / TODO

- Check: `python3 scripts/build.py check src/sim -no-entry-point`; test: `python3 scripts/build.py test src/sim` (21 tests: fixed math, isqrt/normalize, walk, sidestep, sidewalk distance/reversal/lockout, crouch, jump, jump directions P1/P2 symmetry, jump-cancel sidestep, SOCD phantom edges, junk-bit mask, state_frame cap, dash/backdash window, lockout/run, pushbox+arena, determinism+golden, snapshot, mirror symmetry, rng).
- Not yet: crouch hurtbox, air attacks, attacks, hit/hurtboxes, 16-frame input buffer, side switching, round logic, ADR 0003 arenas in `src/game`.
