# System: sim

- **Package:** `src/sim` (files: file map below). Tests are NOT in this package: they live in `tests/sim` ([tests.md](tests.md)); `src/sim/testing.odin` is the only test-support file (public `test_*` wrappers of a few private internals).
- **Status:** movement graybox (walk / dash / sidestep / sidewalk / crouch / jump / crouch walk / crouch dash) + input ring buffer and data-driven cancel table (KBD etc.) + blocking (4 attack levels, hitstun / blockstun, pushback; no health, damage or KO; [combat.md](combat.md)) + the Phase 1 hand moves (command table, directional singles, string links; ADR 0019) + knockdown loop and wakeup (rolls, tech rolls, quickstand, wake attacks; [grounded.md](grounded.md)) + facing rules ([facing.md](facing.md)), all implemented and tested. The rules themselves are in [movement.md](movement.md); this page is the implementation reference.
- **Owner doc updated:** 2026-12-23 (docs pass)

## Purpose

Deterministic 60 Hz fighting-game core (ADR 0002/0003/0005): 3D ground-plane movement in fixed-point. No floats, no allocation, imports nothing. All procs `proc "contextless"`.

## Architecture: the state pattern (ADR 0007)

Each `Fighter_State` OWNS its behaviour through one row of the read-only `STATE_TABLE` (`src/sim/state.odin`). The table lives outside `Game_State` (no proc pointer is ever hashed, copied or rolled back); `Fighter.state` is a plain 4-byte enum and the same snapshot/hash rules as before apply.

```odin
State_Handlers :: struct {
    enter, exit:     proc(f)              // seed / clear per-state fields
    update:          proc(f, ^Step_Ctx)   // pass 1: timers, physics, timeouts
    control:         proc(f, ^Step_Ctx)   // pass 2: input decisions of free states
    motion:          proc(f, tangent) -> (d, orbit)
}
```

- **One transition function.** `enter_state(f, new)` (= `transition(&STATE_TABLE, f, new)`) runs `exit` of the old state, sets `state`, resets `state_frame`, runs `enter` of the new one. It is the ONLY place that assigns `Fighter.state` (test `test_state_only_transition_assigns_fighter_state` scans every non-test source file). Re-entering the same state is a restart (both hooks run). A corrupt old state skips `exit`.
- **A state owns update OR control.** Timed / physical states (Sidestep, Dash_F, Backdash, Pre_Jump, Jump, Landing, Bt_Turn, Rising, Guard, Attack, Hit_Stun, Block_Stun) have `update`; free states (Neutral, Walk_F/B, Run, Crouch, Crouch_Block, Sidewalk, Bt_Neutral, Bt_Walk_Away, Bt_Crouch) have `control`. `update` runs first; `control` then runs on the state `update` left behind, so a timeout hands over to the free-state logic in the same step (Backdash ends -> Neutral rules apply that frame).
- **Hooks that exist**: `enter` of Sidestep and Dash_F starts the 2nd-press tracking (`hold_age = 1`); `exit` of Jump lands the fighter (`y = vy = jump_d = prejump_len = 0`); `exit` of Attack drops the move (`atk = has_hit = 0`); `exit` of Hit_Stun / Block_Stun clears `stun_len` / `block_stance` (the counter-hit mark included). Because exit hooks clear fields, code that sets fields for the NEW state does it after `enter_state` (see `enter_stun`, `jump_update`).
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

The `step` around it: sanitize both fighters -> `canonical_input` (ADR 0018) -> per fighter `update_fighter`, `motion` (+ pushback), orbit projection -> `resolve_bodies` (pushbox, wall loop) -> `resolve_combat` -> `realign_facing` -> `frame += 1`.

Interrupt rows (stage 3, first match, at most one can match):

| Priority | Row | Fires when |
|---|---|---|
| 1 | `Pre_Jump>Sidestep U` | 2nd Up while a plain hop is still grounded (`prejump_len == PREJUMP_FRAMES`) |
| 2 | `Jump>Sidestep U (late)` | 2nd Up after a plain hop took off, within `UP_DOUBLETAP_WINDOW - PREJUMP_FRAMES` frames; Jump's exit hook lands the fighter |

Ground rules (stage 5, for `ground_control`, first applicable wins; Run, Crouch and Sidewalk run their own gate first, then this list):

| Priority | Rule | Applies when | Does |
|---|---|---|---|
| 1 | `attack_start` | walking or crouching AND an unconsumed attack press within `ATTACK_BUFFER_FRAMES` | start the move picked by `move_for_command(button, direction on the press frame)` (beats every movement input; ADR 0019) |
| 2 | `dash_f` | f,f tap AND walking (Neutral/Walk) | Dash_F |
| 3 | `backdash` | b,b tap AND (walking or Run) | Backdash |
| 4 | `crouch_dash` | walking or crouching AND `f, n, d, d/f` read from the history ring (`crouch_dash_input`, window `CROUCH_DASH_WINDOW`) | Crouch_Dash (consumes the buffered inputs) |
| 5 | `chain_up` | sideways chain grace > 0, Up edge, no f/b held | Sidestep +z (no pending, no jump) |
| 6 | `chain_down` | grace > 0, Down edge, no f/b held | Sidestep -z |
| 7 | `sidestep_down` | d,d tap | Sidestep -z |
| 8 | `sidestep_up` | u,u tap | Sidestep +z |
| 9 | `jump` | Up edge | Pre_Jump (`PREJUMP_DIAG_FRAMES` if f/b held, else `PREJUMP_FRAMES`) |
| 10 | `crouch_block` | Down and Back held | Crouch_Block (no pending window) |
| 11 | `crouch_walk` | Down and Forward held, not in Run | Crouch_Walk (no pending window, like d/b) |
| 12 | `crouch` | Down held AND (already crouched OR held `VERT_PENDING_DOWN` frames) | Crouch |
| 13 | `run_hold` | in Run AND forward held | stay in Run |
| 14 | `walk_f` | forward held | Walk_F |
| 15 | `walk_b` | back held | Walk_B |
| 16 | `idle` | always (must stay last) | Neutral |

**ADR 0017 stun exit:** `stun_update` (`states_combat.odin`) ends Hit_Stun / Block_Stun through `recover_free(f, c, false)`; the `STUN_RECOVER_FREE` switch is gone. A held `b` after a stun is `Guard`, not `Walk_B`.

**ADR 0015 additions (smooth transitions, movement.md section 21):** the single end-of-recovery helper `recover_free(f, c, jump, landing)` lives in `states_ground.odin` (the old `recover_held` is gone); `CANCEL_TABLE` has 18 appended buffered recovery rows (names end in `(buf)`, `LEGACY_ROWS` = 31 older rows before them; Landing @ `LANDING_FRAMES`, Guard @ `GUARD_CANCEL_FRAME`, Backdash, Dash_F, Rising); `try_cancel` sets the Pre_Jump length from the held directions for a `to == .Pre_Jump` row; `landing_update` hops again at once on a held `u` without a fresh edge (`LANDING_REJUMP_FROM`); `running_control` runs the ground rules a second time when a Run ends on a released key. Ablation switches `SMOOTH_ROWS` / `SMOOTH_REJUMP` / `SMOOTH_RUN` / `SMOOTH_RECOVER` (`#config`, default true) exist only for the differential hash proof. The audit tool is `tools/transitions` (`make transitions`).

**ADR 0014 additions:** stage 8 `bt_gate` (not a table: idle states <-> the four back-turned states with the 122 / 118 deg hysteresis, `states_back.odin`) runs after the cancel / interrupt / update / control stages, also after a cancel. Release of a crouch posture (`crouch_control`): `b` = Guard, FULL crouch (`hold_age - 1 >= FULL_CROUCH_FRAMES`) = Rising, else Neutral + ground rules. `recover_held` is the end-of-recovery helper of Landing and Bt_Turn. `transition` carries the crouch-posture counter (`hold_age`) across Crouch / Crouch_Block / Crouch_Walk / Crouch_Dash / Bt_Crouch and zeroes it when the posture ends. `sidewalk_control` runs the 6 f ease-out (`hold_age` = ease frame). Sidestep / Sidewalk steps pass through `wall_slide`. Cancel rows appended: `Rising>CrouchBlock` / `Rising>Guard` (`Back_Hold`) / `Rising>Crouch`, `CD>CrouchDash` (`Crouch_Motion`) / `CD>Dash_F` / `CD>Sidestep U/D` / `CD>CrouchBlock` / `CD>Guard`. See movement.md section 22.

Stage 2 rows are listed with frame data in [movement.md](movement.md) section 10.4. Gates before the list: `crouch_control` (Down released -> Rising only after a full crouch, see above), `running_control` (`dist <= RUN_STOP_DIST` -> Neutral + `wr_grace_frames`), `sidewalk_control` (held Up/Down keeps orbiting, else chain grace + Neutral + the list). Rising and Guard have no `control`: they are locked until their timer ends.

**Knockdown / wakeup chain in the priority tables (ADR 0009, 0010):** `Air_Hit` and `Kd_Bounce` have no `control`; they run their `update` (`air_hit_update`: arc, then `Kd_Bounce`; `kd_bounce_update`: the 7 f tech window, frames 0..6 call `try_tech`, then the orientation state in `kd_orientation`). The four grounded states (`FUFA FDFT FUFT FDFA`) have a `control` (`grounded_control`) that runs `WAKE_RULES`; all the other wake states (`Wake_Stand`, `Wake_Crouch`, the rolls, tech rolls, `Quick_Back_Roll`, `Wake_Backdash`, the four wake attacks) have an `update` only. None of them has a row in `CANCEL_TABLE`, `INTERRUPT_TABLE` or `GROUND_RULES` (stages 2 and 3 never fire for them, no dash / sidestep / cancel can start from a roll). `is_knockdown_state` = the whole chain (`kd_orient` / `kd_stay` ride along, `transition` wipes them when the fighter leaves it); `is_lockout_state` = `Air_Hit`, `Kd_Bounce`, the grounded four, `Wake_Stand`, `Wake_Crouch` (hits on these are recorded only, no reaction); rolls, `Wake_Backdash` and wake attacks are NOT lockouts (a hit interrupts them, geometry decides what can hit: 0.3 m volume). Hits (`resolve_combat` pass B, in order): blocked -> Block_Stun; defender is a lockout -> recorded only; row has `knockdown` -> `knock_down` (-> `Air_Hit`, `tech = row.can_tech`); otherwise Hit_Stun (a Jump victim: recorded only).

### Wakeup rules (`WAKE_RULES`, `states_wake.odin`, ADR 0010)

`grounded_control` runs these rows first-applicable-wins, then (no row applied) `state_frame >= kd_stay` -> `Wake_Stand`. Priority, highest first (checked against this list by `test_wake_happy_wake_rules_match_documented_priority`): wake attacks beat `d/b` and the rolls.

| # | Row | Input (P1 style, P2 mirrored) | Result |
| --- | --- | --- | --- |
| 1 | `spring_kick` | b or f held now / 1 f ago + 3+4 chord, only FUFA / FDFT | Spring_Kick |
| 2 | `toe_kick` | d held now / 1 f ago + 3 or 4, only FUFA / FUFT | Toe_Kick |
| 3 | `wake_low_kick` | 3 | Wake_Low_Kick |
| 4 | `wake_mid_kick` | 4 | Wake_Mid_Kick |
| 5 | `side_roll_r` | d+1 (the `1` press with d held, no delay) | Side_Roll_R (foreground, -z) |
| 6 | `roll_fl` | u and f recent (both down now or 1 f ago), no d | Roll_FL (diagonal forward + background) |
| 7 | `roll_fr` | d and f recent, no u | Roll_FR (diagonal forward + foreground) |
| 8 | `side_roll_l` | `1`, or u alone (also u/b) one frame after its press | Side_Roll_L (background, +z) |
| 9 | `wake_crouch` | d or d/b alone (not d/f) one frame after its press | Wake_Crouch |
| 10 | `roll_f` | f alone one frame after its press (no u / d recent) | Roll_F |
| 11 | `roll_b` | b alone one frame after its press (no u / d recent) | Roll_B |

**Direction timing:** a direction is *recent* when it is down now or was down 1 f ago. A plain u / d / f / b fires one frame after its press edge (`dir_fire`: held and not freshly pressed, or its edge was 1 f ago; a key already down when the body settles fires at once), which is the time the second key of a diagonal has to arrive. A diagonal fires on the first frame both keys are recent. So two keys within 1 f = the diagonal, 2+ f apart = the first key's plain move and the second does nothing.

The direction rows also wait one frame while a 3 / 4 press is still maturing (`kick_maturing`), so `f+3+4` and `d+3` read as the spring / toe kick and not as a roll.

No pending buffer on the ground any more (ADR 0012): a plain `u` / `d` / `f` / `b` rolls on the press. With no row applying the fighter lies until `kd_stay` and rises on its own (`Wake_Stand`). End of recovery (one helper, `recover_free`): `u` held at the end of a `Wake_Stand` -> `Pre_Jump`, `d/b` -> `Crouch_Block`, `b` -> `Guard`, otherwise `Neutral` with the ground rules running in the same step (so `d` held -> `Crouch`, no dead frame).

**Roll taps (ADR 0012):** `roll_update` (shared by the six rolls) runs `roll_tap_watch` every frame: a 2nd press of the roll's direction during the first roll (<= `DOUBLE_TAP_WINDOW` frames in) sets `hold_age = 1` (queued; `second_press_held` keeps it counting in roll states); on the final frame a queued tap restarts the same roll (`enter_state`, no dead frame) if `roll_chain_ok` finds room. `kd_stay` holds the roll ordinal (1 .. `ROLL_CHAIN_MAX` = 2, clamped by `sanitize_knockdown`), so a 3rd tap changes nothing. Holding never chains. On `Roll_B` a 2nd `b` held 7 frames cancels into `Wake_Backdash`. Crouch_Walk / Crouch_Dash: `crouch_dash_input` (`input.odin`), `crouch_dash_update` (`states_dash.odin`), `is_walker` (push.odin: Crouch_Walk shoves like Walk_F).

**Motion hooks** use the radial axis (`toward`, passed to every `motion` hook), never `face`: `Roll_F` / `Roll_B` 1.1 m, `Roll_FL` / `Roll_FR` (diagonals: `motion_roll_diag`, 0.707 x ROLL_SPEED on the radial and the tangent axis, no orbit projection), `Side_Roll_*` / `Tech_Roll_*` orbit the opponent (distance kept), `Quick_Back_Roll` 0.8 m, `Wake_Backdash` 1.0 m after a 10 f rise, `Spring_Kick` 1 m. `yields_to_pushbox` states (rolls, tech rolls, `Quick_Back_Roll`, `Spring_Kick`) take the whole overlap in `resolve_bodies`: the roller is stopped at 0.90 m, the opponent is never shoved.

### Facing (ADR 0011)

`face` is a hashed unit vector that no longer tracks the opponent every step. `realign_facing` (end of `step`) snaps it to the opponent only for a fighter that ends the step in `Walk_F`, `Dash_F`, `Run`, `Sidestep` or `Sidewalk` (the mover always faces the opponent); `starts_attack` snaps it once when an `Attack` or wake attack is entered (startup, from the start-of-step opponent position) and the move then keeps it. Everything else (idle, `Walk_B`, `Guard`, crouch family, `Backdash`, `Jump`, stun, the knockdown / wakeup chain incl. rolls) keeps its facing; a non-unit stored `face` (zero / hostile) is re-aimed. Radial and tangent axes come from the line between the fighters, so `f` / `b` / `u` / `d` do not depend on `face`. `update_facing` (aim both) remains for `init` and tests only.

### File map (`src/sim`)

| File | Contents |
|---|---|
| `fighter.odin` | tuning constants, `Fighter_State`, `Fighter`, `Game_State`, size asserts |
| `input.odin` | `Button`/`Input`, `canonical_input` (SOCD at the input boundary), `read_dirs`, ring-buffer queries, tap tracker, buffered scans, `Step_Ctx`, `read_step_input` |
| `state.odin` | `State_Handlers`, `STATE_TABLE`, `enter_state` / `transition`, dispatch (`run_update/control/motion`), shared hooks |
| `cancel.odin` | `CANCEL_TABLE`, `try_cancel`, `INTERRUPT_TABLE`, `try_interrupt` |
| `states_ground.odin` | `GROUND_RULES`, `ground_control`, crouch / run gates, Rising, Guard, walk / crouch-walk / run motion |
| `states_dash.odin` | Dash_F, Backdash |
| `states_side.odin` | Sidestep, Sidewalk, chain grace |
| `states_air.odin` | Pre_Jump, Jump, Landing |
| `states_back.odin` | back-turned stance: `bt_gate`, `bt_control`, `bt_turn_update`, `motion_bt_walk` (ADR 0014) |
| `states_combat.odin` | Attack (incl. the string link), Hit_Stun, Block_Stun, `cmd_dir_of`, `attack_buffered` (button + direction -> move row), `start_attack`, `enter_stun` |
| `states_knockdown.odin` | Air_Hit, Kd_Bounce, `knock_down`, `is_grounded_state`, `is_knockdown_state` (whole chain), `is_lockout_state`, `kd_orientation`, `sanitize_knockdown` |
| `states_wake.odin` | `WAKE_RULES`, `grounded_control`, Wake_Stand / Wake_Crouch, rolls, tech rolls (`try_tech`), Wake_Backdash, wake attacks, wake motion hooks (the shared end-of-recovery helper `recover_free` is in `states_ground.odin`) |
| `combat.odin` | `Move_Def` attack table = command table (`move_for_command`, `is_move_row`, `Cmd_Dir`, `Move_Source`), `frame_advantage`, counter-hit, volumes, guard matrix, `resolve_combat`, pushback, `sanitize_combat` |
| `push.odin` | orbit projection, `wall_slide`, pushbox, wall loop (`resolve_bodies`), facing (`realign_facing`, `starts_attack`) |
| `sim.odin` | `init`, `rng_next`, `state_hash`, `update_fighter`, `sanitize`, `step` |
| `fixed.odin` | 16.16 fixed-point math |
| `testing.odin` | TEST SUPPORT ONLY: public `test_*` wrappers of the private procs / tables the tests in `tests/sim` exercise (`test_enter_state`, `test_transition`, `test_state_table`, `test_ground_rules`, ...); no behaviour of its own |

### How to add a state

1. Append the name to `Fighter_State` in `fighter.odin` (append only: older state numbers must not move; the enum is hashed).
2. Write its handlers in the matching `states_*.odin`: `update` for a timed / physical state, `control` for a free state (never both), `motion` if it moves, `enter` / `exit` only to seed or clear fields tied to the state itself.
3. Add one row to `STATE_TABLE`. The compiler enforces nothing about missing rows, so `test_state_free_states_have_control_and_timed_states_have_update` and `test_state_motion_hooks_exactly_for_moving_states` list the expected sets: update them too.
4. Enter it ONLY through `enter_state`. Set fields the new state needs AFTER the call whenever the OLD state has an exit hook that clears them (Jump, Attack, Hit_Stun, Block_Stun). `start_attack` writes `atk` / `has_hit` AFTER the call (a string link re-enters Attack, whose exit hook clears them, ADR 0019); `rule_jump_run` and `try_cancel` still set fields before the call, which is safe only because they run from states without an exit hook. Move them after the call if that ever changes. Never write `f.state =`.
5. Need it reachable by input? Add a row to `GROUND_RULES` (mind the priority), or to `CANCEL_TABLE` (append at the end so `last_cancel` indices stay stable). Update the tables above, the golden hashes only if behaviour of existing paths changed (it must not).
6. Add `Fighter` fields only with a hashed-layout decision (ADR + `#assert` sizes + golden hashes).

### How to add an attack

Append a `Move_Def` row (named fields, `id` = row number; `damage` / `chip_on_block` / `hitstop` stay 0, they are data only) to `ATTACKS` in `combat.odin`. Give it `button` and `dir` (that is its command: `move_for_command`) and a `source` tag; rows 1..4 are the neutral move of each button, 5..8 the wake attacks (never a command), 9.. the directional moves and string links (a follow-up is a row with flag `String_Link` named by its starter's `link_to` and window `cancel_from_frame` .. `cancel_until_frame`). The Attack state needs no change: `attack_update` (which also takes the string link), the volumes and `resolve_combat` read the row. `atk` stays one `i32`, no layout change. Document it in [combat.md](combat.md) section 3 and run `make framedata`.

## Public API

- `Fixed :: distinct i32` (16.16): `fixed_from_int`, `fixed_to_int` (floors), `fixed_mul`, `fixed_div`, `fixed_neg`, `fixed_abs`, `fixed_clamp`, `FIXED_ONE/MAX/MIN`
- `Vec2 {x, z: Fixed}`: `vec2_add/sub/neg/scale/perp/length/normalize`; `isqrt(u64) -> u64` (floor)
- `Button :: enum u8 {Up, Down, Left, Right, B1(LP), B2(RP), B3(LK), B4(RK)}`; `Input :: bit_set[Button;u16]`
- Debug harness (not an input, never recorded for replay): `force_knockdown(^Game_State, idx, orientation)`, `reset_match(^Game_State)` (= `init`); see [grounded.md](grounded.md)
- `init(^Game_State)`, `step(^Game_State, [2]Input)`, `rng_next` (xorshift32), `state_hash` (FNV-1a over raw bytes)

## Data

`Game_State {frame u32, rng u32, fighters [2]Fighter}` = 592 bytes (ADR 0034: `Fighter` 292 bytes = the 192 below + `input_hist48 [48]u16`, the 48-tick ring of the canonical pad in slot `hist_n % 48`, + `free_mark`, the history tick of the last non-actionable to actionable change, used by `Unbufferable`; stance rows: combat.md 2h). Before that `Game_State` = 392 bytes, `Fighter` = 192 bytes (was 164 B; ADR 0031 appended `btn_mark` and `resume` {`from`, `frame`, `hold_age`, `mark`, `face`}; before that (31 movement words (124 B) + 8 combat words (32 B) + 2 knockdown words (`kd_orient`, `kd_stay`, 8 B), `side_chain` included; was 156 B / 320 B before the knockdown loop, ADR 0009): `pos Vec2` (x,z), `y` (height, 0 = grounded), `face Vec2` (unit vector toward opponent), `state Fighter_State` (i32 enum: Neutral, Walk_F, Walk_B, Sidestep, Sidewalk, Dash_F, Run, Backdash, Crouch, Pre_Jump, Jump, Crouch_Block, Rising, Guard, Attack, Hit_Stun, Block_Stun, Air_Hit, Kd_Bounce, FUFA, FDFT, FUFT, FDFA, Wake_Stand, Wake_Crouch, Roll_F, Roll_B, Side_Roll_L, Side_Roll_R, Wake_Backdash, Tech_Roll_L, Tech_Roll_R, Quick_Back_Roll, Wake_Low_Kick, Wake_Mid_Kick, Toe_Kick, Spring_Kick, Crouch_Walk, Crouch_Dash, Quick_Stand, Roll_FL, Roll_FR; 42 states), `state_frame` (frames since entry; entry frame reads 0; saturates at `STATE_FRAME_CAP` = 100000), `tap_dir`, `tap_timer` (double-tap tracker), `prev_input` (u32 of last Input bits), `side_dir` (+1 Up / -1 Down), `vy` (vertical speed, Jump only), `jump_d` (Vec2 horizontal velocity locked at takeoff), `wr_grace_frames` (set to 6 on Run auto-exit, only decrements; Phase 2 hook), `hold_age` (frames the 2nd press of a double-tap has been held continuously; 0 = not tracking), `prejump_len` (takeoff delay chosen at the Up press), `down_held` (consecutive Down frames, capped at `VERT_PENDING_DOWN`), `input_hist [16]u16` (canonical Input of the last 16 frames, ring; ADR 0018), `hist_n` (frames pushed; this frame sits in slot `hist_n & 15`), `cancel_mark` (`hist_n` when buffered inputs were last consumed), `last_cancel` (1 + `CANCEL_TABLE` index of the last cancel, 0 = none), `cancel_n` (`hist_n` of that step; lets the overlay mark it), combat: `atk` (1..4 while Attack, 5..8 in the wake attacks), `has_hit`, `stun_len`, `block_stance` (Block_Stun 0 / 1 stance; Hit_Stun 0 / 2 = counter-hit, ADR 0017), `push_left` (Fixed), `out_kind`/`out_level`/`out_frame` (last attack result, see combat.md section 4), knockdown: `kd_orient` (grounded state to settle into; 0 outside the chain; Air_Hit / Kd_Bounce may carry the flag bit `KD_NO_TECH` 0x100), `kd_stay` (grounded duration; `KD_STAY_AFTER_ROLL` 1 on a post-roll Wake_Stand; 0 outside). Wake attacks reuse `atk` (5..8). `vy` / `jump_d` / `y` are also live in `Air_Hit`. All fields 4 bytes, no padding (`#assert`ed), so byte hash/compare and `snap := state` are valid.

## Coordinate / camera / input convention (render and input must match)

- World ground plane is (x, z); 1.0 = 1 meter. **+x = camera-right, +z = into the screen (away from camera).** Camera looks along +z with x to the right. `y` is up.
- P1 starts at x = -2 (camera-left), P2 at x = +2. No side switching in the graybox (P1 stays left unless they orbit past each other, which the orbit design does not allow).
- Inputs are screen-relative as polled: Left/Right/Up/Down.
  - **Forward**: P1 = Right, P2 = Left. **Back** = opposite.
  - **Up = jump** (double-tap = sidestep into the screen, +z background); **Down = crouch** (double-tap = sidestep toward the camera, -z). Both players use the same z sign (axis = `perp(P1.face)`, with P1.face = normalize(P2-P1) = (1,0) at start; perp(x,z) = (-z,x)).
- `face` = unit vector, re-aimed at the opponent only by the actions listed in "Facing (ADR 0011)" above (it is NOT recomputed every step any more). `init` aims both; P2.face = -P1.face there.
- SOCD (ADR 0018): Left+Right = neither, Up+Down = neither, on the LATCHED input.
- **Input boundary:** `step` runs every pad through `canonical_input` (public, contextless: junk bits above the 8 buttons dropped, L+R cleared, U+D cleared, B1..B4 never touched, stateless) before anything else, so `prev_input`, the ring, press edges, taps and the hash only see the canonical pad. `read_dirs` still cancels (a no-op on canonical input).

## Movement rules

The rules (double-tap windows, tap vs hold, no-other-direction, Run, vertical pending, Rising, sideways chain, body push, held-Up re-jump, crouch walk / dash, rolls) are written ONCE in [movement.md](movement.md) sections 1-7, 19 and 20, with their constants in section 13. Implementation notes that are not rules:

- **Press edges** come from the newly-pressed bit of the CANONICAL pad (`inp - prev_input`) AND the direction being active. Since L+R is neutral, hold R, add L (n), release L is `f, n, f`: a real double tap, like the clean input (ADR 0018; before it, the raw ring made this a "phantom edge" case).
- The double-tap tracker (`tap_dir` / `tap_timer`) is overwritten by any other direction press; a chord voids it; `hold_age` counts the 2nd press for tap vs hold; the buffered variants (`double_tap`, `buffered_double_tap`, `first_tap_quick`, `other_dir_pressed_at`) read the 16-frame ring and are what the cancel rows use.
- Sidestep / Sidewalk **orbit**: all displacement is computed from pre-step positions; the moved point is re-projected onto the circle around the opponent's pre-step position with the pre-step radius (normalize * radius). Distance stays constant (drift < 1/16 over 60 frames of sidewalk), no float trig.
- **Airborne pushbox rule**: the pushbox is purely horizontal; `y` is ignored, so a jumper cannot pass through or land inside the opponent and `face` never flips.
- **Facing** (ADR 0011): see "Facing" above; the orbit tangent comes from the P1 -> P2 geometry, not from `face`.
- Resolution order per step: update fighters -> displacement from old positions (symmetric, order independent; pushback from a hit is added here) -> pushbox separation (half each, rounded up) -> arena clamp -> if the wall re-created overlap, move only the fighter nearer the center -> clamp again -> `resolve_combat` (hit / block, simultaneous) -> `realign_facing`. The wall step repeats clamp + separate up to `WALL_ITERS` (6) times, stopping once overlap <= `WALL_TOL` (1/1024 m), so after every `step` the overlap is <= 1/256 m for all inputs incl. sanitized out-of-arena states.
- Arena: circle of `ARENA_RADIUS` around the origin; clamp = normalize * radius (can exceed by ~1-2 raw units).

## Input ring buffer + cancel table (Phase 2)

- **Ring**: `read_step_input` (`input.odin`) pushes the masked input first thing each step. Stored absolute and already canonical (P1/P2 mapping applied when read), so helpers take the fighter index. Part of the hashed state, so snapshots/rollback include it.
- **Pure helpers** (all `proc "contextless"`, `Rel_Dir {Fwd, Back, Up, Down}`): `hist_input(f, ago)` (0 = this frame; >15 = empty), `dir_pressed_at`, `dir_released_at`, `pressed_within(f, idx, dir, n)` (this frame + n-1 before), `released_within`, `held_for(f, idx, dir, n)` (n <= 16), `double_tap(f, idx, dir, window)` (2nd press now, 1st 1..window frames back), `button_pressed_within(f, btn, n)`. Press edge = raw button newly down AND post-SOCD direction active (same rule as `update_fighter`). The oldest slot (15) has no predecessor, so presses are detectable up to 14 frames back.
- **Tap trackers kept** (`tap_dir/tap_timer/hold_age`): not migrated onto the buffer. The tracker clears itself after a completed double-tap ; a buffer `double_tap` would count a 3rd tap as another double. Cancel rows therefore accept the live tracker flag OR a buffered double-tap.
- **`CANCEL_TABLE`** (`[?]Cancel_Row{name, from, from_frame, to, input}`, first eligible row wins; order = taps, d/b, lone b). `try_cancel` (`cancel.odin`) runs right after the tap flags are computed and before the state advances (stage 2 of the step order above); a cancel enters the target fresh (`state_frame = 0`, own duration/lockout, `hold_age` 1 for Dash_F/Sidestep) and ends that step's logic. There is no free movement: every target has its normal duration, Guard has `GUARD_FRAMES`.
- **Frame semantics**: `state_frame` is 0 on the entry step; each later step adds 1 before logic runs. A row is eligible when `state_frame >= from_frame`, i.e. `from_frame` = the Nth step after the entry step (0-based). Backdash from_frame 8 means the 9th step of the backdash (8 steps of retreat already happened).
- **Inputs** (`Cancel_Input`): `Tap_F/B/U/D` = double-tap (tracker flag or buffered pair, windows `DOUBLE_TAP_WINDOW` / `_VERT`); `Back_Press` = back press edge; `Down_Back` = d/b held now OR the combo became active inside the buffer window (so d/b held since before the state also fires); `Press_U/Press_D` = buffered single press edge; `Press_U_F/Press_D_F` = the same but only if forward was held on the press frame; `Back_Raw` = back button edge of the canonical pad (it used to ignore SOCD; since ADR 0018 `f+b` is neutral so there is no edge while `f` is held).
- **Buffering across state exits**: edge-type inputs (taps, back press, d/b edge) count if they happened up to `CANCEL_BUFFER_FRAMES` (6) frames before the evaluation, so they fire exactly on the first eligible step; 7 frames early is lost (unless d/b is still held). A fired cancel, a normal dash/backdash/sidestep and the interrupt-table sidestep cancels all call `consume_inputs` (`cancel_mark = hist_n`): only presses newer than the mark are live (both presses of a double-tap must be live), so nothing fires twice.
- **Guard** (new `Fighter_State.Guard`): the "standing guard" target. Stationary stance of `GUARD_FRAMES` (8) locked frames, then Neutral (the ground logic runs that same step, so a held b becomes Walk_B). Blocks High/Mid like a standing block ([combat.md](combat.md)).
- **Rows** (name, from@frame -> to, input): `BD>Sidestep U/D (BDC)` Backdash@8 -> Sidestep, u,u/d,d; `BD>CrouchBlock (KBD)` Backdash@8 -> Crouch_Block, d/b; `SS>Dash_F` Sidestep@6, f,f; `SS>Backdash` Sidestep@6, b,b; `SS>CrouchBlock` Sidestep@6, d/b; `SS>Guard` Sidestep@6, b; `DF>Sidestep U/D` Dash_F@5, u,u/d,d; `DF>CrouchBlock` Dash_F@5, d/b; `DF>Guard` Dash_F@5, b; `Run>Sidestep U/D` Run@0, single u/d press (`Press_U/Press_D`: Up/Down never jump or crouch in Run); `Run>Guard` Run@0, `Back_Raw` (a b press edge from a pad without `f`; `f+b` is neutral since ADR 0018); appended last (after the Rising rows, so older row indices are unchanged): `DF(f held)>Sidestep U/D` Dash_F@5, `Press_U_F/Press_D_F` (single u/d pressed while f was held); `CB>Backdash`, `Crouch>Backdash`, `Rising>Backdash` (KBD) @0, b,b; `Rising>Dash_F` @0, f,f; `Rising>Sidestep U/D` @0, u,u/d,d.
- **KBD loop**: b,b -> (hold d/b, fires at Backdash frame 8 or the first eligible step) Crouch_Block -> release b / re-tap b,b with d held (Crouch_Block <-> Crouch while b toggles) -> Backdash cancel -> ... Interpretation: any crouch-family state (Crouch_Block, Crouch, Rising) may cancel into Backdash on b,b, since toggling b with d held passes through Crouch. Side effect: b,b from a plain crouch is now a backdash (previously none; `test_crouch_block_and_pending` waits 12f between its back presses).
- **Measured** (`test_kbd_vs_raw_backdash`, 57 frames): KBD x3 retreats about 2.95 m vs 4.75 m for four back-to-back raw b,b (3 whole blocks of 20f); KBD is NOT farther in this graybox (it trades distance for guard coverage, which is invisible until blocking exists).

## Tuning

All movement constants (value, file:line, what raising it does) are in [movement.md](movement.md) section 13; combat constants in [combat.md](combat.md) section 7. They are integer const expressions (`FIXED_ONE * 45 / 1000`, no float literals) at the top of `src/sim/fighter.odin`. Sanitize bounds (`JUMP_Y_CAP`, `HIST_N_CAP`, `STATE_FRAME_FLOOR`, `STATE_FRAME_CAP`) live there too.

## Conventions

- `fixed_mul`/`fixed_div` round toward zero (symmetric for negatives) and saturate to i32; `fixed_div` by 0 gives max/min by sign of `a` (0 if `a==0`). `fixed_abs(min)` = max. `vec2_length` saturates; `vec2_normalize(0)` = 0.
- Symmetry is a tested invariant: mirrored inputs give mirrored positions (`p2.x == -p1.x`, same z), which depends on the rounding convention.
- Golden hashes change only deliberately with sim behavior / layout changes. **ADR 0031 (`Fighter` 192 B, `Game_State` 392 B): `GOLDEN_HASH_900` = `0x8e6798163062e162`, `GOLDEN_KBD_HASH` = `0x8c818f34e5151f37`, `GOLDEN_COMBAT_HASH` = `0x0fa251f3fab042c5`; layout moved all three, the behaviour proofs are in ADR 0031 (new file `src/sim/move_buffer.odin`).** Older: (`Fighter` 164 B, `Game_State` 336 B; ADR 0012 crouch walk): 900 f `GOLDEN_HASH_900` = `0xe44850d696a04c1d`, KBD `GOLDEN_KBD_HASH` = `0xbc59aded461c65df` (unchanged since the layout change), combat `GOLDEN_COMBAT_HASH` = `0xf4c310e980b95c36`** (constants in `tests/sim/sim_test.odin`, `sim_suite_smoke_test.odin`, `sim_suite_block_test.odin`, each with its own history comment; the differential proofs are in ADRs 0011 and 0012). Moving the tests into `tests/` changed no hash. Older values: ADR 0011 (facing) `0xf38263daccc7c433` / `0xbc59...` / `0xfb19d89ac78af639`; before it `0x3e623f790af7bada` / `0xbc59...` / `0xa05c0f29626e73ec`; before ADR 0009 (156 B) `0x632e158e47c2f3da` / `0xa918e557069d6d7f` / `0xd4fcf391b2e8b9cc`. The ADR 0010 wakeup pass changed no layout and no hash. Earlier history is in git.
- Combat first pass (with health, `Fighter` 164 B): 900 f `0x5e35bb718e6ab240`, KBD `0xbd7e6ff900201177`, combat `0x9150f5069fce5cd2`; replaced when health was removed (layout shrink only, combat.md section 6). Earlier values are in git history.
- `step` canonicalizes inputs itself, so replays/netcode may pass raw bits (`canonical_input` is the single definition; the recorder stores its output).
- **Sanitize** (`sanitize`, top of every `step`, both fighters): hostile/corrupted state (bad snapshot or packet, memory damage) is clamped into the documented ranges before the step: invalid `state` enum -> Neutral; `state_frame` to [`STATE_FRAME_FLOOR` (-64), `STATE_FRAME_CAP`]; `tap_dir` to 0..4, `tap_timer` 0..12, `hold_age` 0..32, `prejump_len` 0..8, `side_chain` 0..13, `down_held` 0..8, `wr_grace_frames` 0..6, `side_dir` to -1..1; `hist_n` outside 0..`HIST_N_CAP` -> 0, `cancel_mark`/`cancel_n` to 0..`hist_n`, `last_cancel` to the table range; ring/`prev_input` junk bits masked; outside `Jump`: `y = vy = 0`, `jump_d = 0`; in `Jump`: `y` to 0..`JUMP_Y_CAP` (2 m), `vy` to +/-2*`JUMP_VY`, `jump_d` to +/-1; `face` components to +/-1; `pos` to a box of arena radius + 1 m. A strict no-op for every state the sim produces itself (golden hashes unchanged). Found by the poison suite: without it a corrupted field could stick forever (e.g. invalid enum, `prejump_len` = max, `cancel_mark` > `hist_n` disabling cancels) or saturate positions into overlap. `frame` is not sanitized (wraps). Combat fields are clamped in `sanitize_combat` (`atk` 0..4 and only in Attack, a stun without length -> Neutral, `push_left` 0..1 m, `out_*` ranges).

## Interactions

`src/main.odin` calls `init`/`step`; render reads `Game_State` read-only (the F1 overlay reads `input_hist` through `hist_input` and `last_cancel`/`CANCEL_TABLE` names).

## Gotchas / TODO

- Check: `python3 scripts/build.py check src/sim -no-entry-point` (`make check` does all packages and the tests); test: `make test` (the sim tests are `tests/sim`: 353 tests, 19 of them test the state pattern (`make test-cat CAT=state`), 42 are combat (`make test-cat CAT=atk`); counts per category: [movement.md](movement.md) section 11.2, layout: [tests.md](tests.md)).
- Not yet: air attacks, counter-hit/launchers/juggles, throws, crouch attacks with a lowered hurt volume, per-character move data, side switching, round logic, ADR 0003 arenas. Combat backlog: combat.md section 10.
