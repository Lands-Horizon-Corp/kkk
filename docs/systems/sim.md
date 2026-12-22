# System: sim

- **Package:** `src/sim` (files: `fighter.odin`, `input.odin`, `state.odin`, `cancel.odin`, `states_*.odin`, `combat.odin` (hit/hurt/blocking, see [combat.md](combat.md)), `push.odin`, `sim.odin`, `fixed.odin`; file map below; tests: `sim_test.odin` + `sim_suite_*_test.odin` = categorized suite, see [movement.md](movement.md) section 11)
- **Status:** movement graybox (walk/dash/sidestep/sidewalk/crouch/jump) + Phase 2 input ring buffer and data-driven cancel table (KBD etc.) + combat blocking-only pass (4 attack levels, blocking, hitstun/blockstun, pushback; no health, damage or KO; see [combat.md](combat.md)) implemented and tested
- **Owner doc updated:** 2026-12-22 (state-pattern refactor, ADR 0007)

## Purpose

Deterministic 60 Hz fighting-game core (ADR 0002/0003/0005): 3D ground-plane movement in fixed-point. No floats, no allocation, imports nothing. All procs `proc "contextless"`.

## Architecture: the state pattern (ADR 0007)

Each `Fighter_State` OWNS its behaviour through one row of the read-only `STATE_TABLE` (`src/sim/state.odin`). The table lives outside `Game_State` (no proc pointer is ever hashed, copied or rolled back); `Fighter.state` is a plain 4-byte enum and the same snapshot/hash rules as before apply.

```
State_Handlers :: struct {
    enter, exit:     proc(f)              // seed / clear per-state fields
    update:          proc(f, ^Step_Ctx)   // pass 1: timers, physics, timeouts
    control:         proc(f, ^Step_Ctx)   // pass 2: input decisions of free states
    motion:          proc(f, tangent) -> (d, orbit)
}
```

- **One transition function.** `enter_state(f, new)` (= `transition(&STATE_TABLE, f, new)`) runs `exit` of the old state, sets `state`, resets `state_frame`, runs `enter` of the new one. It is the ONLY place that assigns `Fighter.state` (test `test_state_only_transition_assigns_fighter_state` scans every non-test source file). Re-entering the same state is a restart (both hooks run). A corrupt old state skips `exit`.
- **A state owns update OR control.** Timed / physical states (Sidestep, Dash_F, Backdash, Pre_Jump, Jump, Rising, Guard, Attack, Hit_Stun, Block_Stun) have `update`; free states (Neutral, Walk_F/B, Run, Crouch, Crouch_Block, Sidewalk) have `control`. `update` runs first; `control` then runs on the state `update` left behind, so a timeout hands over to the free-state logic in the same step (Backdash ends -> Neutral rules apply that frame).
- **Hooks that exist**: `enter` of Sidestep and Dash_F starts the 2nd-press tracking (`hold_age = 1`); `exit` of Jump lands the fighter (`y = vy = jump_d = prejump_len = 0`); `exit` of Attack drops the move (`atk = has_hit = 0`); `exit` of Hit_Stun / Block_Stun clears `stun_len` / `block_stance`. Because exit hooks clear fields, code that sets fields for the NEW state does it after `enter_state` (see `enter_stun`, `jump_update`).
- **Priority lives in tables**, not in branch order: `CANCEL_TABLE`, `INTERRUPT_TABLE` (`cancel.odin`) and `GROUND_RULES` (`states_ground.odin`) are ordered arrays; the first applicable row wins and a later row can never override it. Changing priority = moving a row, visible in a diff and checked against the tables below by `test_state_*_match_documented_*`.

### Step order and rule priority

`update_fighter` runs these stages for each fighter, in this order (`STEP_STAGES` in `sim.odin`):

| # | Stage | What it does |
|---|---|---|
| 1 | `read_input` | timers tick, history ring push, hold tracking, press edges, tap tracker (`read_step_input`) |
| 2 | `cancel_table` | first eligible `CANCEL_TABLE` row wins and ENDS this fighter's step (target entered fresh, inputs consumed) |
| 3 | `interrupt_table` | inline cancels that do NOT end the step (a hop snapped back into a Sidestep) |
| 4 | `state_update` | `STATE_TABLE[state].update`: timeouts, jump arc, Sidestep restart / Sidewalk switch |
| 5 | `state_control` | `STATE_TABLE[state].control` on the state left by stage 4: the ground rule list |

The `step` around it: sanitize both fighters -> mask input -> per fighter `update_fighter`, `motion` (+ pushback), orbit projection -> `resolve_bodies` (pushbox, wall loop) -> `resolve_combat` -> facing -> `frame += 1`.

Interrupt rows (stage 3, first match, at most one can match):

| Priority | Row | Fires when |
|---|---|---|
| 1 | `Pre_Jump>Sidestep U` | 2nd Up while a plain hop is still grounded (`prejump_len == PREJUMP_FRAMES`) |
| 2 | `Jump>Sidestep U (late)` | 2nd Up after a plain hop took off, within `UP_DOUBLETAP_WINDOW - PREJUMP_FRAMES` frames; Jump's exit hook lands the fighter |

Ground rules (stage 5, for `ground_control`, first applicable wins; Run, Crouch and Sidewalk run their own gate first, then this list):

| Priority | Rule | Applies when | Does |
|---|---|---|---|
| 1 | `attack_start` | walking or crouching AND an unconsumed attack press within `ATTACK_BUFFER_FRAMES` | start the move (beats every movement input) |
| 2 | `dash_f` | f,f tap AND walking (Neutral/Walk) | Dash_F |
| 3 | `backdash` | b,b tap AND (walking or Run) | Backdash |
| 4 | `chain_up` | sideways chain grace > 0, Up edge, no f/b held | Sidestep +z (no pending, no jump) |
| 5 | `chain_down` | grace > 0, Down edge, no f/b held | Sidestep -z |
| 6 | `sidestep_down` | d,d tap | Sidestep -z |
| 7 | `sidestep_up` | u,u tap | Sidestep +z |
| 8 | `jump` | Up edge | Pre_Jump (`PREJUMP_DIAG_FRAMES` if f/b held, else `PREJUMP_FRAMES`) |
| 9 | `crouch_block` | Down and Back held | Crouch_Block (no pending window) |
| 10 | `crouch` | Down held AND (already crouched OR held `VERT_PENDING_DOWN` frames) | Crouch |
| 11 | `run_hold` | in Run AND forward held | stay in Run |
| 12 | `walk_f` | forward held | Walk_F |
| 13 | `walk_b` | back held | Walk_B |
| 14 | `idle` | always (must stay last) | Neutral |

Stage 2 rows are listed with frame data in [movement.md](movement.md) section 10.4. Gates before the list: `crouch_control` (Down released -> Rising), `running_control` (`dist <= RUN_STOP_DIST` -> Neutral + `wr_grace_frames`), `sidewalk_control` (held Up/Down keeps orbiting, else chain grace + Neutral + the list). Rising and Guard have no `control`: they are locked until their timer ends.

### File map (`src/sim`)

| File | Contents |
|---|---|
| `fighter.odin` | tuning constants, `Fighter_State`, `Fighter`, `Game_State`, size asserts |
| `input.odin` | `Button`/`Input`, SOCD `read_dirs`, ring-buffer queries, tap tracker, buffered scans, `Step_Ctx`, `read_step_input` |
| `state.odin` | `State_Handlers`, `STATE_TABLE`, `enter_state` / `transition`, dispatch (`run_update/control/motion`), shared hooks |
| `cancel.odin` | `CANCEL_TABLE`, `try_cancel`, `INTERRUPT_TABLE`, `try_interrupt` |
| `states_ground.odin` | `GROUND_RULES`, `ground_control`, crouch / run gates, Rising, Guard, walk / run motion |
| `states_dash.odin` | Dash_F, Backdash |
| `states_side.odin` | Sidestep, Sidewalk, chain grace |
| `states_air.odin` | Pre_Jump, Jump |
| `states_combat.odin` | Attack, Hit_Stun, Block_Stun, `start_attack`, `enter_stun` |
| `combat.odin` | attack table, volumes, guard matrix, `resolve_combat`, pushback, `sanitize_combat` |
| `push.odin` | orbit projection, pushbox, wall loop (`resolve_bodies`), facing |
| `sim.odin` | `init`, `rng_next`, `state_hash`, `update_fighter`, `sanitize`, `step` |
| `fixed.odin` | 16.16 fixed-point math |

### How to add a state

1. Append the name to `Fighter_State` in `fighter.odin` (append only: older state numbers must not move; the enum is hashed).
2. Write its handlers in the matching `states_*.odin`: `update` for a timed / physical state, `control` for a free state (never both), `motion` if it moves, `enter` / `exit` only to seed or clear fields tied to the state itself.
3. Add one row to `STATE_TABLE`. The compiler enforces nothing about missing rows, so `test_state_free_states_have_control_and_timed_states_have_update` and `test_state_motion_hooks_exactly_for_moving_states` list the expected sets: update them too.
4. Enter it ONLY through `enter_state`. Set fields the new state needs AFTER the call whenever the OLD state has an exit hook that clears them (Jump, Attack, Hit_Stun, Block_Stun). Today `start_attack`, `rule_jump_run` and `try_cancel` set fields before the call; that is safe only because they run from states without an exit hook. Move them after the call if that ever changes. Never write `f.state =`.
5. Need it reachable by input? Add a row to `GROUND_RULES` (mind the priority), or to `CANCEL_TABLE` (append at the end so `last_cancel` indices stay stable). Update the tables above, the golden hashes only if behaviour of existing paths changed (it must not).
6. Add `Fighter` fields only with a hashed-layout decision (ADR + `#assert` sizes + golden hashes).

### How to add an attack

Append a row to `ATTACKS` in `combat.odin` (row i = button B(i+1); the table length is tied to `ATTACK_BUTTONS`), or extend both. The Attack state needs no change: `attack_update`, the volumes and `resolve_combat` read the row. Document it in [combat.md](combat.md) section 3 and run `make framedata`.

## Public API

- `Fixed :: distinct i32` (16.16): `fixed_from_int`, `fixed_to_int` (floors), `fixed_mul`, `fixed_div`, `fixed_neg`, `fixed_abs`, `fixed_clamp`, `FIXED_ONE/MAX/MIN`
- `Vec2 {x, z: Fixed}`: `vec2_add/sub/neg/scale/perp/length/normalize`; `isqrt(u64) -> u64` (floor)
- `Button :: enum u8 {Up, Down, Left, Right, B1(LP), B2(RP), B3(LK), B4(RK)}`; `Input :: bit_set[Button;u16]`
- `init(^Game_State)`, `step(^Game_State, [2]Input)`, `rng_next` (xorshift32), `state_hash` (FNV-1a over raw bytes)

## Data

`Game_State {frame u32, rng u32, fighters [2]Fighter}` = 320 bytes. `Fighter` = 156 bytes (31 movement words (124 B) + 8 combat words (32 B), `side_chain` included; was 164 B / 336 B before health and `out_dmg` were removed): `pos Vec2` (x,z), `y` (height, 0 = grounded), `face Vec2` (unit vector toward opponent), `state Fighter_State` (i32 enum: Neutral, Walk_F, Walk_B, Sidestep, Sidewalk, Dash_F, Run, Backdash, Crouch, Pre_Jump, Jump, Crouch_Block, Rising, Guard, Attack, Hit_Stun, Block_Stun), `state_frame` (frames since entry; entry frame reads 0; saturates at `STATE_FRAME_CAP` = 100000), `tap_dir`, `tap_timer` (double-tap tracker), `prev_input` (u32 of last Input bits), `side_dir` (+1 Up / -1 Down), `vy` (vertical speed, Jump only), `jump_d` (Vec2 horizontal velocity locked at takeoff), `wr_grace_frames` (set to 6 on Run auto-exit, only decrements; Phase 2 hook), `hold_age` (frames the 2nd press of a double-tap has been held continuously; 0 = not tracking), `prejump_len` (takeoff delay chosen at the Up press), `down_held` (consecutive Down frames, capped at `VERT_PENDING_DOWN`), `input_hist [16]u16` (masked raw Input of the last 16 frames, ring), `hist_n` (frames pushed; this frame sits in slot `hist_n & 15`), `cancel_mark` (`hist_n` when buffered inputs were last consumed), `last_cancel` (1 + `CANCEL_TABLE` index of the last cancel, 0 = none), `cancel_n` (`hist_n` of that step; lets the overlay mark it), combat: `atk` (1..4 while Attack), `has_hit`, `stun_len`, `block_stance`, `push_left` (Fixed), `out_kind`/`out_level`/`out_frame` (last attack result, see combat.md section 4). All fields 4 bytes, no padding (`#assert`ed), so byte hash/compare and `snap := state` are valid.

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
- Double-tap (shared `tap_dir`/`tap_timer`, one direction tracked at a time): second press edge of the same direction within the window (inclusive, press-to-press): `DOUBLE_TAP_WINDOW` (10) for f,f / b,b, `DOUBLE_TAP_WINDOW_VERT` (12) for d,d. Fwd -> Dash_F, back -> Backdash, Up/Down -> Sidestep. `UP_DOUBLETAP_WINDOW` (12) for u,u, independent of `PREJUMP_FRAMES` (8): a 2nd Up after takeoff (gaps 9..12) snaps the plain hop to the ground and Sidesteps (late cancel). Single taps/holds never dash or sidestep.
- **No other direction in between (all double-taps)**: a double-tap is the SAME direction twice with no press edge of any other direction (fwd/back/up/down, post-SOCD, a held key does not count) from the 1st tap through the 2nd. The tracker overwrites `tap_dir` on any other press; a frame with two direction press edges (a chord, e.g. Down+Right) voids any pending tap and starts none. Releasing Crouch / Crouch_Block arms no tap (the old synthetic crouch-release d tap and `down_dirty` are gone). For Up/Down the first press must also be a quick tap (`first_tap_quick`: released within `TAP_MAX_FRAMES` of its press edge, before the 2nd press), checked on the live tracker and in `buffered_double_tap`; a held crouch / hop key never pairs; a tracker pair with no first press in the ring never pairs. The buffer `double_tap`/`buffered_double_tap` (and so every cancel row using them) reject a pair when `other_dir_pressed_at` is true on any frame between the two presses inclusive. Repros fixed: `[Down x4][Down+Right x4][Down x4][none x4][Down x3]` and `[Down x20][Down+Right x3][none x3][Down x3]` no longer sidestep; `[Down x20][none x5][Down x3]` no longer sidesteps either (crouch release arms no tap).
- **Tap vs hold** (`hold_age`, ONLY for these two uses): the 2nd press of a double-tap starts `hold_age = 1`; it counts continuous frames the key stays held and resets to 0 on release. Tap = released with `hold_age <= TAP_MAX_FRAMES` (6); hold = still held at `hold_age == 7`.
  - u,u / d,d: tap = plain Sidestep (full 18f arc). Hold: at `hold_age` 7 the Sidestep switches to Sidewalk immediately and keeps orbiting while held.
  - f,f: tap = Dash_F runs `DASH_FRAMES` (14) then Neutral (Walk_F if f held). Hold: at dash frame `DASH_RUN_CHECK_FRAME` (12), evaluated ONCE with the pre-step distance: `dist > RUN_MIN_DIST` (2.5) -> Run, else Neutral -> Walk_F (f held). Released after age 7 but before frame 12 counts as a tap.
- **Run**: stays until f is released or `dist <= RUN_STOP_DIST` (1.2): then Walk_F if f held else Neutral, and `wr_grace_frames = 6` (decrements each step, otherwise a no-op in Phase 1).
- **Body pushing** (replaces the old velocity clamp): a Walk_F fighter keeps walking into the opponent's pushbox (`PUSHBOX_MIN_DIST` 0.90). The overlap is resolved along r by role, never player index: if exactly one fighter is in Walk_F, the non-walker takes `PUSH_DEFENDER_PCT` (85%) and the walker the remainder (15%, so the overlap is fully resolved); the shoved fighter's state does not change. Both walking, or no walker (sidestep/jump landings etc.): symmetric 50/50. If the arena clamp then re-creates an overlap, the fighter nearer the center takes all of it (so a pinned defender pushes the remainder back onto the walker; both at the wall split). RUN is ineligible in contact: Run auto-exits at `dist <= RUN_STOP_DIST` (1.2) which contains contact, and the dash->Run check needs `dist > 2.5`, so a Run can never start or continue while touching.
- Dashes start from Neutral/Walk (Dash_F) or Neutral/Walk/Run (Backdash) via the ground logic, or from other states only through `CANCEL_TABLE` rows. Dash_F/Backdash: fixed duration, cancellable only per the table.
- **Held Up re-jump**: when a Jump lands and Up is still held (post-SOCD), the fighter enters `Pre_Jump` with `prejump_len = RE_JUMP_FRAMES` (3) instead of Neutral: no 12f pending, no sidestep cancel (the cancel needs `prejump_len == PREJUMP_FRAMES`; the same value is kept through a plain hop as the late-cancel marker and cleared on landing), direction re-captured from f/b at each takeoff. Cycle = 29 frames (3 grounded + 26 air). Releasing Up on the ground stops it after the next landing (a started Pre_Jump still takes off). Sidestep/Sidewalk/side_chain rules are unchanged (held Up after a Sidestep is still Sidewalk).
- **Vertical pending (`VERT_PENDING_DOWN` = 8; Up has `PREJUMP_FRAMES` = 8 and `UP_DOUBLETAP_WINDOW` = 12)**: the first Up/Down press from a free ground state keeps the fighter standing.
  - Up: enters `Pre_Jump` (grounded, standing; takeoff after `PREJUMP_FRAMES` = 8). A 2nd Up press edge up to and including the 12th gap frame starts Sidestep +z: while in Pre_Jump (gaps <= 8) it cancels the pre-jump; in `Jump` with `state_frame <= UP_DOUBLETAP_WINDOW - PREJUMP_FRAMES` and the plain-hop marker it is a late cancel (`y = 0`, `vy = 0`, `jump_d` cleared, `prejump_len = 0`, Sidestep). Gap 13 = a jump plus a separate press. Otherwise takeoff: `Jump` with `vy = JUMP_VY`; horizontal velocity captured from what is held that frame (fwd = `face * JUMP_F_SPEED`, back = `-face * JUMP_B_SPEED`, none = straight up), locked. Holding Up never bunny-hops.
  - **Diagonal bypass**: if fwd or back is already held on the frame of the Up press edge, `prejump_len = PREJUMP_DIAG_FRAMES` (3) and there is no sidestep cancel. A direction added after the Up press does not change the choice (pre-jump). (3 is an interpretation; tune it.)
  - Down: standing stays standing; `Crouch` begins only once Down has been held `VERT_PENDING_DOWN` (8) frames (`down_held`). Releasing earlier never crouches; a 2nd Down press within the window cancels into Sidestep -z with no crouch frames. Down+Back (d/b) bypasses the delay: `Crouch_Block` on frame 1. Already crouched (Crouch/Crouch_Block) -> no delay. Down held while walking falls through to the walk logic until the pending ends.
- **Crouch / Crouch_Block / Rising**: level-triggered while Down held (Crouch_Block if Back also held; Crouch_Block blocks Low, see combat.md). No movement or dashes. Releasing Down enters `Rising` for `RISING_FRAMES` (8) then Neutral (ground logic applies the same frame). Rising is a lockout; only a vertical double-tap cancels it into Sidestep. The release arms nothing: a Down press afterwards (during Rising it is held until Rising ends) follows the normal rules (plain d pending 8 f then Crouch, d/b instant Crouch_Block). Only a fresh quick d,d inside Rising cancels into Sidestep -z.
- **Sidestep**: `SIDESTEP_FRAMES` (18), completes even if released. At the end, any held vertical direction (same or opposite) -> Sidewalk in that direction, else Neutral.
- **Continuous sideways**: while in Sidestep, tapping the SAME direction again re-triggers it: the full arc restarts (`state_frame = 0`; chosen over "extend" for simplicity/determinism; symmetric). Presses in Sidestep/Sidewalk never start pending windows (those states do not run the ground logic): no Pre_Jump/Crouch mid-orbit. Leaving a sideways move (Sidestep end, Sidewalk release) arms `side_chain = SIDEWAYS_CHAIN_FRAMES` (12; counted from the leaving step, press gap 1..12 works): a fresh PLAIN Up/Down press (no fwd/back held, either direction) starts a new Sidestep in that direction immediately, with no pending/pre-jump/crouch. After 12 frames normal rules apply (single Up = pending/jump, single Down = pending/crouch; double-tap still sidesteps). d/b still gives instant Crouch_Block and Up+fwd/back still takes the diagonal jump (those win over the chain). While still IN Sidestep the opposite direction does not re-trigger: it is picked up at Sidestep expiry or, in Sidewalk, reverses the orbit.
- **Realistic-timing table** (`test_realistic_double_tap_table`: press 3f, 2nd press held 2f/12f): u,u works for press-to-press gap <= 12 (Sidestep; Sidewalk if 2nd held >= 7; gaps 9..12 are late cancels of an airborne hop); gap >= 13 is a plain jump and the 2nd Up is a separate press. d,d works for gap <= 12; gap >= 13 is two ordinary presses (2nd held -> Crouch after 8f). This is window timing, not routing; tune `UP_DOUBLETAP_WINDOW` / `DOUBLE_TAP_WINDOW` if human taps (gap ~6..14) feel too tight.
- **Sidewalk rule (B2)**: reached from Sidestep expiry or the hold switch. While in Sidewalk the currently held vertical direction (Up or Down, no fresh edge needed) sets `side_dir`, so reversing switches the orbit without dropping to Neutral; releasing both -> Neutral (then walk/crouch logic same frame). Sidewalk cannot start from plain Neutral/Crouch with a held key.
- **Facing**: `face` auto-updates (toward the opponent) in every non-airborne state. While in `Jump` it is LOCKED at the takeoff facing (the opponent's face keeps tracking); auto-facing resumes the frame after landing. The orbit tangent is derived from the P1->P2 geometry, not from `face`, so a locked face never skews orbits. P1/P2 mirror symmetry (positions, y, states) is tested incl. jumps.
- Sidestep/Sidewalk **orbit**: all displacement is computed from pre-step positions; the moved point is re-projected onto the circle around the opponent's pre-step position with the pre-step radius (normalize * radius). Distance stays constant (drift < 1/16 over 60 frames of sidewalk), no float trig.
- **Airborne pushbox rule**: the pushbox is purely horizontal; `y` is ignored. A jumper cannot pass through or land inside the opponent (they push each other like walkers), so no crossovers and no landing pops, and `face` never flips. Revisit when attacks/air hitboxes exist.
- Resolution order per step: update fighters -> displacement from old positions (symmetric, order independent; pushback from a hit is added here) -> pushbox separation (half each, rounded up) -> arena clamp -> if the wall re-created overlap, move only the fighter nearer the center -> clamp again -> `resolve_combat` (hit/block, simultaneous) -> facing (locked in Jump and Attack). The wall step repeats clamp + separate up to `WALL_ITERS` (6) times, stopping once overlap <= `WALL_TOL` (1/1024 m), so after every `step` the overlap is <= 1/256 m for all inputs incl. sanitized out-of-arena states (worst measured 64 raw = 1/1024 m).
- Arena: circle of `ARENA_RADIUS` around origin; clamp = normalize * radius (can exceed by ~1-2 raw units).
- **Run + vertical / back**: in Run (and Dash_F with f held) a single Up/Down press edge is a Sidestep cancel, never a jump or crouch; a back press edge in Run fires Run>Guard even with f still held (see movement.md section 5).

## Input ring buffer + cancel table (Phase 2)

- **Ring**: `read_step_input` (`input.odin`) pushes the masked input first thing each step. Stored raw/absolute (P1/P2 mapping and SOCD applied when read), so helpers take the fighter index. Part of the hashed state, so snapshots/rollback include it.
- **Pure helpers** (all `proc "contextless"`, `Rel_Dir {Fwd, Back, Up, Down}`): `hist_input(f, ago)` (0 = this frame; >15 = empty), `dir_pressed_at`, `dir_released_at`, `pressed_within(f, idx, dir, n)` (this frame + n-1 before), `released_within`, `held_for(f, idx, dir, n)` (n <= 16), `double_tap(f, idx, dir, window)` (2nd press now, 1st 1..window frames back), `button_pressed_within(f, btn, n)`. Press edge = raw button newly down AND post-SOCD direction active (same rule as `update_fighter`). The oldest slot (15) has no predecessor, so presses are detectable up to 14 frames back.
- **Tap trackers kept** (`tap_dir/tap_timer/hold_age`): not migrated onto the buffer. The tracker clears itself after a completed double-tap ; a buffer `double_tap` would count a 3rd tap as another double. Cancel rows therefore accept the live tracker flag OR a buffered double-tap.
- **`CANCEL_TABLE`** (`[?]Cancel_Row{name, from, from_frame, to, input}`, first eligible row wins; order = taps, d/b, lone b). `try_cancel` (`cancel.odin`) runs right after the tap flags are computed and before the state advances (stage 2 of the step order above); a cancel enters the target fresh (`state_frame = 0`, own duration/lockout, `hold_age` 1 for Dash_F/Sidestep) and ends that step's logic. There is no free movement: every target has its normal duration, Guard has `GUARD_FRAMES`.
- **Frame semantics**: `state_frame` is 0 on the entry step; each later step adds 1 before logic runs. A row is eligible when `state_frame >= from_frame`, i.e. `from_frame` = the Nth step after the entry step (0-based). Backdash from_frame 8 means the 9th step of the backdash (8 steps of retreat already happened).
- **Inputs** (`Cancel_Input`): `Tap_F/B/U/D` = double-tap (tracker flag or buffered pair, windows `DOUBLE_TAP_WINDOW` / `_VERT`); `Back_Press` = back press edge; `Down_Back` = d/b held now OR the combo became active inside the buffer window (so d/b held since before the state also fires); `Press_U/Press_D` = buffered single press edge; `Press_U_F/Press_D_F` = the same but only if forward was held on the press frame; `Back_Raw` = raw back button edge ignoring SOCD.
- **Buffering across state exits**: edge-type inputs (taps, back press, d/b edge) count if they happened up to `CANCEL_BUFFER_FRAMES` (6) frames before the evaluation, so they fire exactly on the first eligible step; 7 frames early is lost (unless d/b is still held). A fired cancel, a normal dash/backdash/sidestep and the interrupt-table sidestep cancels all call `consume_inputs` (`cancel_mark = hist_n`): only presses newer than the mark are live (both presses of a double-tap must be live), so nothing fires twice.
- **Guard** (new `Fighter_State.Guard`): the "standing guard" target. Stationary stance of `GUARD_FRAMES` (8) locked frames, then Neutral (the ground logic runs that same step, so a held b becomes Walk_B). Blocks High/Mid like a standing block ([combat.md](combat.md)).
- **Rows** (name, from@frame -> to, input): `BD>Sidestep U/D (BDC)` Backdash@8 -> Sidestep, u,u/d,d; `BD>CrouchBlock (KBD)` Backdash@8 -> Crouch_Block, d/b; `SS>Dash_F` Sidestep@6, f,f; `SS>Backdash` Sidestep@6, b,b; `SS>CrouchBlock` Sidestep@6, d/b; `SS>Guard` Sidestep@6, b; `DF>Sidestep U/D` Dash_F@5, u,u/d,d; `DF>CrouchBlock` Dash_F@5, d/b; `DF>Guard` Dash_F@5, b; `Run>Sidestep U/D` Run@0, single u/d press (`Press_U/Press_D`: Up/Down never jump or crouch in Run); `Run>Guard` Run@0, `Back_Raw` (raw b press, wins over a held f); appended last (after the Rising rows, so older row indices are unchanged): `DF(f held)>Sidestep U/D` Dash_F@5, `Press_U_F/Press_D_F` (single u/d pressed while f was held); `CB>Backdash`, `Crouch>Backdash`, `Rising>Backdash` (KBD) @0, b,b; `Rising>Dash_F` @0, f,f; `Rising>Sidestep U/D` @0, u,u/d,d.
- **KBD loop**: b,b -> (hold d/b, fires at Backdash frame 8 or the first eligible step) Crouch_Block -> release b / re-tap b,b with d held (Crouch_Block <-> Crouch while b toggles) -> Backdash cancel -> ... Interpretation: any crouch-family state (Crouch_Block, Crouch, Rising) may cancel into Backdash on b,b, since toggling b with d held passes through Crouch. Side effect: b,b from a plain crouch is now a backdash (previously none; `test_crouch_block_and_pending` waits 12f between its back presses).
- **Measured** (`test_kbd_vs_raw_backdash`, 57 frames): KBD x3 retreats about 2.95 m vs 4.75 m for four back-to-back raw b,b (3 whole blocks of 20f); KBD is NOT farther in this graybox (it trades distance for guard coverage, which is invisible until blocking exists).

## Tuning (movement constants at the top of `fighter.odin`, placeholders, per frame; combat constants are in combat.md section 7)

| Constant | Value |
|---|---|
| `WALK_F_SPEED` / `WALK_B_SPEED` | 0.045 / 0.035 |
| `SIDESTEP_FRAMES` / `SIDESTEP_DISTANCE` | 18 / 1.0 (speed = dist/frames) |
| `SIDEWALK_SPEED` | 0.030 |
| `DASH_FRAMES` / `DASH_SPEED` | 14 / 0.108 (2.4x walk_f) |
| `BACKDASH_FRAMES` / `BACKDASH_SPEED` | 18 / 0.091 (2.6x walk_b) |
| `RUN_SPEED` | 0.126 (2.8x walk_f) |
| `DOUBLE_TAP_WINDOW` / `DOUBLE_TAP_WINDOW_VERT` | 10 (f,f / b,b) / 12 (d,d); `UP_DOUBLETAP_WINDOW` 12 (u,u) |
| `TAP_MAX_FRAMES` | 6 (tap <= 6, hold >= 7) |
| `DASH_RUN_CHECK_FRAME` / `RUN_MIN_DIST` / `RUN_STOP_DIST` | 12 / 2.5 / 1.2 |
| `WR_GRACE_FRAMES` | 6 (counter only decrements in Phase 1) |
| `RISING_FRAMES` | 8 |
| `VERT_PENDING_DOWN` | 8 |
| `PREJUMP_FRAMES` / `PREJUMP_DIAG_FRAMES` | 8 / 3 |
| `SIDEWAYS_CHAIN_FRAMES` | 12 (grace after leaving Sidestep/Sidewalk) |
| `PUSH_DEFENDER_PCT` | 85 (share of a Walk_F shove's overlap given to the non-walking fighter) |
| `PUSHBOX_RADIUS` / `PUSHBOX_MIN_DIST` / `ARENA_RADIUS` | 0.45 / 0.90 / 8.0 |
| `START_X` | 2.0 |
| `JUMP_VY` / `GRAVITY` | 12.5*g / 0.0064 per frame (26 frames air, apex ~0.54 m) |
| `JUMP_F_SPEED` / `JUMP_B_SPEED` | = `WALK_F_SPEED` / `WALK_B_SPEED` |
| `STATE_FRAME_CAP` | 100000 |
| `RE_JUMP_FRAMES` | 3 (grounded Pre_Jump after landing with Up still held) |
| `GUARD_FRAMES` | 8 |
| `CANCEL_BUFFER_FRAMES` | 6 (look-back for buffered cancel inputs; 7 frames early is lost) |
| `HIST_LEN` | 16 |
| `JUMP_Y_CAP` / `HIST_N_CAP` / `STATE_FRAME_FLOOR` | 2 m / 0x3FFFFFFF / -64 (sanitize bounds only) |

Constants are integer const expressions (`FIXED_ONE * 45 / 1000`); no float literals.

## Conventions

- `fixed_mul`/`fixed_div` round toward zero (symmetric for negatives) and saturate to i32; `fixed_div` by 0 gives max/min by sign of `a` (0 if `a==0`). `fixed_abs(min)` = max. `vec2_length` saturates; `vec2_normalize(0)` = 0.
- Symmetry is a tested invariant: mirrored inputs give mirrored positions (`p2.x == -p1.x`, same z), which depends on the rounding convention.
- Golden hashes change only deliberately with sim behavior/layout changes. **Current (blocking-only, `Fighter` 156 B): 900 f `GOLDEN_HASH_900` = `0x632e158e47c2f3da`, KBD `GOLDEN_KBD_HASH` = `0xa918e557069d6d7f`, combat `GOLDEN_COMBAT_HASH` = `0xd4fcf391b2e8b9cc`; the state-pattern refactor (ADR 0007) did not change them.** History: `0x7e4ca56d855d49bd` (plain-Up takeoff 12 f -> 8 f, then `Fighter.down_dirty` removed: Fighter 128 B; KBD `0xe63dbd695c9d0407`). Before that `0xfeab5a072f3a91f2` (changed in Phase 2 by the +52 byte Fighter layout (ring, marks, last_cancel), the Guard state, held-Up re-jump and the cancel table (crouch-family b,b, Rising dash); previous `0xe85fe1d3de3b14bd` = body pushing + 12f vertical windows on top of Rules v2: new timings/constants, pending windows, Rising/Crouch_Block, tap/hold, run rules, air facing lock, 3 new Fighter fields +16 bytes).
- Combat first pass (with health, `Fighter` 164 B): 900 f `0x5e35bb718e6ab240`, KBD `0xbd7e6ff900201177`, combat `0x9150f5069fce5cd2`; replaced when health was removed (layout shrink only, combat.md section 6). Earlier values are in git history.
- `step` masks inputs itself, so replays/netcode may pass raw bits.
- **Sanitize** (`sanitize`, top of every `step`, both fighters): hostile/corrupted state (bad snapshot or packet, memory damage) is clamped into the documented ranges before the step: invalid `state` enum -> Neutral; `state_frame` to [`STATE_FRAME_FLOOR` (-64), `STATE_FRAME_CAP`]; `tap_dir` to 0..4, `tap_timer` 0..12, `hold_age` 0..32, `prejump_len` 0..8, `side_chain` 0..13, `down_held` 0..8, `wr_grace_frames` 0..6, `side_dir` to -1..1; `hist_n` outside 0..`HIST_N_CAP` -> 0, `cancel_mark`/`cancel_n` to 0..`hist_n`, `last_cancel` to the table range; ring/`prev_input` junk bits masked; outside `Jump`: `y = vy = 0`, `jump_d = 0`; in `Jump`: `y` to 0..`JUMP_Y_CAP` (2 m), `vy` to +/-2*`JUMP_VY`, `jump_d` to +/-1; `face` components to +/-1; `pos` to a box of arena radius + 1 m. A strict no-op for every state the sim produces itself (golden hashes unchanged). Found by the poison suite: without it a corrupted field could stick forever (e.g. invalid enum, `prejump_len` = max, `cancel_mark` > `hist_n` disabling cancels) or saturate positions into overlap. `frame` is not sanitized (wraps). Combat fields are clamped in `sanitize_combat` (`atk` 0..4 and only in Attack, a stun without length -> Neutral, `push_left` 0..1 m, `out_*` ranges).

## Interactions

`src/game` calls `init`/`step`; render reads `Game_State` read-only (the F1 overlay reads `input_hist` through `hist_input` and `last_cancel`/`CANCEL_TABLE` names).

## Gotchas / TODO

- Check: `python3 scripts/build.py check src/sim -no-entry-point`; test: `python3 scripts/build.py test src/sim` (194 tests: 19 of them test the state pattern (`make test-cat CAT=state`), 42 are combat (`make test-cat CAT=atk`); 175 before the state tests; 178 before health/KO were removed (3 KO tests deleted); the earlier 133: 46 below + the 61-test categorized suite + 11 perfection-pass tests + 15 u,u window / first-tap tests, see [movement.md](movement.md) section 11; the 46 = Phase 2 adds ring buffer, cancel rows boundary/mirror/wrong-state, buffer window, consumption, Run rows, KBD loop/vs raw/mirror/snapshot, held-Up re-jump. Earlier 32: the above plus Rules v2: crouch/pending/Crouch_Block/Rising, crouch->sidestep window, diagonal jump bypass, tap vs hold, dash vs run + auto-exit, pushbox clamp, air facing lock, continuous sideways, v2 mirror symmetry).
- Not yet: air attacks, counter-hit/launchers/juggles, throws, crouch attacks with a lowered hurt volume, per-character move data, side switching, round logic, ADR 0003 arenas in `src/game`. Combat backlog: combat.md section 10.
