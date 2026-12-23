# 0031. Control feel: buffered movement, held-crouch hurt cylinder, clean reserved-chord cancel

- **Status:** accepted
- **Date:** 2026-12-23

## Context

The controls are the core of the game. A play audit of the four recordings and the Phase 4 review left three symptoms that tests did not catch because they pass by design:

1. **Lost movement presses.** A dash `f,f`, backdash `b,b`, sidestep `u,u` / `d,d` or jump `u` pressed while the fighter could not act (attack recovery, Hit_Stun / Block_Stun, the wake moves) was lost: the live tap flag exists only on the frame of the second press, and the attack buffer (4 f) is not a movement buffer. Only Landing, Guard, Backdash, Dash_F and Rising had buffered cancel rows (ADR 0015, 6 f). `docs/systems/transitions-attacks.md` showed it as `2 f tap 6 f before the end: -` for every move row and phase.
2. **Held-crouch hurtbox.** A `d+` move pressed from a held crouch (`d+1`, `d/b+2`, `d/f+1`, `d+3` ...) had the standing hurt cylinder for its first frames (the sim has no stance memory), while the pose is still crouched, so a High hit a visibly crouched fighter (the known limit of ADR 0027).
3. **Reserved-chord flash.** A single that starts and a reserved partner (`1+3`, `2+4`, `1+4`, `2+3`, or a chord with no move) that arrives 1 to 2 ticks later showed 1 to 2 ticks of Attack, then `recover_free` restarted the fighter from the held keys: a restarted Guard lockout, a lost Run / crouch posture, lost walking ticks, and every buffered input spent.

User decisions (2026-12-23): fix all three in the sim; keep the locked buffers 4 / 6 / 16; "attack buffering beats movement buffering"; do not delay singles (i10 baseline and goldens).

## Decision

### 1. Buffered movement out of a recovery (`src/sim/move_buffer.odin`)

`buffered_move_start(f, c, defence)` runs on the step a recovery hands over (inside `recover_free`, at the end of an Attack, and at the end of `Quick_Back_Roll`). It samples the SAME direction ring and the SAME unconsumed-edge rule the cancel rows use (`buffered_double_tap`, `buffered_press`, now parameterised by the window), so **nothing invents an edge**: a double tap is two press edges with no other direction between them and a quick first tap for `u` / `d`, exactly as live.

- **Window `MOVE_BUFFER_FRAMES` = 8.** The second press (or the single Up press) may be up to 8 frames old on the exit step; the first press of a pair may be older, bounded by the tap window of the key and by the 16-frame ring (it must be at most 14 frames old: widest legal gap `min(tap window, 14 - age of the second press)`). `ATTACK_BUFFER_FRAMES` 4, `CANCEL_BUFFER_FRAMES` 6 and `HIST_LEN` 16 are untouched.
- **Priority = the ground-rule order:** a buffered **attack press wins** (`attack_buffered != 0` returns false here, the ground rules then start the move; a chord counts as an attack press), then `f,f` Dash_F, `b,b` Backdash, `d,d` Sidestep (-1), `u,u` Sidestep (+1), a single `u` Pre_Jump (diagonal delay when `f` / `b` is held). Never buffered out of a recovery: the crouch dash motion `f,n,d,d/f` (roadmap Phase 6 rule).
- **Fired once:** the fired press is consumed (`consume_inputs`), so it cannot fire twice and the older presses behind it cannot leak into the next state. A pending attack start also consumes (unchanged), so a movement pressed before the attack never fires after it.
- **Defence keys (stun exits only):** a back press (`b` or `d/b`) made in the stun and already released answers with Guard (the key still held is what `recover_free` always did: held `b` Guard, held `d/b` Crouch_Block, held `d` Crouch). `b,b` is a backdash first. A released `d/b` tap has no Crouch_Block (a held posture that `crouch_control` would leave the same step). After an attack recovery a released `b` tap is NOT a Guard (a held `b` walks back there).
- **Which states buffer** (probe table, press 3 frames before the end of each state, old tree vs new, `tests/sim/sim_suite_ctrl_test.odin` pins the new column):

  | Source state | Before | After |
  | --- | --- | --- |
  | Attack (end of every move row) | lost | f,f b,b d,d u,u u fire on the exit step |
  | Hit_Stun, Block_Stun (recover_free) | lost | same, plus a released `b` tap = Guard |
  | Wake_Stand, Wake_Crouch (d not held), Quick_Stand, Wake_Backdash, Tech_Roll_L / R, Quick_Back_Roll, the four wake kicks | lost | same |
  | Bt_Turn (the committed turn) | lost | same (a decision: the turn stays a lockout, only the press is remembered) |
  | Landing, Guard, Rising, Backdash, Dash_F | buffered by the ADR 0015 rows (6 f cancel buffer) | unchanged |
  | Sidestep, Sidewalk, Crouch_Dash, Jump, Pre_Jump, Air_Hit, Kd_Bounce, grounded, Roll_* | partly / lost | unchanged (see "Remaining lost presses") |

### 2. Held-crouch hurt cylinder (stance memory = `Resume.from`)

`start_attack` records the state the move started from (`Fighter.resume`, see 3). If it was a crouch posture (`Crouch`, `Crouch_Block`, `Crouch_Walk`, `Crouch_Dash`) the fighter keeps the **crouch hurt cylinder (1.0 m) for its first `CROUCH_START_HURT_FRAMES` = 5 frames** (`state_frame` 0 .. 4), the ticks the pose needs to rise out of the squat (`tests/anim/squat_test.odin` `CROUCH_EXIT_EASE` 5). After that the move's own rules decide: the crush window of a Low (ADR 0027, frames 1..44 etc.), the standing cylinder of the shallow mids (`d/f+1..4`, `d+1`, `d/b+2`). A move started from a STAND (including `d+` pressed on the frame the direction arrives, and every `Rising` / WS start) has no memory: ADR 0027 is unchanged for it. A string link or a Phase 6 `FC` / `WS` start does not inherit it (`resume` is cleared on a link; a chord that replaces a single keeps it, counted from the chord's frame 0). A Mid or Low hits the crouched fighter on every frame, as before. The move that has no row of its own from the crouch (`d+2`, `d/b+1` start the neutral jab) also has the 5 frames.

**Phase 6 compatibility.** `Resume.from` is the single "where did this move come from" fact. Phase 6 can read it for `FC` / `WS` rules (`Rising` is a valid `from`), and a longer crouch window per move (the roadmap's "up to 10 f of `d` hold with crouched hurtbox") is a data field away: `CROUCH_START_HURT_FRAMES` becomes a `Move_Def` number. `is_crouched` stays the one place a hurt height is chosen.

### 3. Clean cancel of a single (reserved pair or chord with no move)

`Fighter.resume = {from, frame, hold_age, mark, face}` is written by `start_attack` (zero outside Attack, cleared by the Attack exit hook, sanitised). `cancel_single` now takes the single **back without a trace**: the same state (`enter_state(from)`), `state_frame` and crouch-posture counter advanced by the ticks the move ran (no Guard restart, Run and crouch posture kept), the facing before the attack snap, `cancel_mark` restored to its value before the press (the buffered inputs the press spent are live again), `owed` ticks of the restored state's motion paid back in this step (`Step_Ctx.owed`, `step` scales the motion), no `record_out` (the move never reached an active frame: no whiff), and the control pass of the restored state runs the same step (no dead frame). A new `Fighter.btn_mark` spends the ATTACK-button presses only (`live_btn`), so the reserved pair stays inert and an older half of an expired pair can never start a move later (found by `test_trans2_chaos`: restoring the whole watermark resurrected a spent `3` as a phantom `f+3`). `attack_provisional(f)` (public) tells the render side which ticks can still be taken back (single, `state_frame <= CHORD_WINDOW_FRAMES`, before the first active frame). Singles are NOT delayed.

### 4. Ablation switches and layout

`CTRL_BUFFER`, `CTRL_CROUCH_START`, `CTRL_CLEAN_CANCEL` (`-define:CTRL_X=false`) restore the old behaviour of each change, for the differential proofs below. `Fighter` 164 -> 192 B (`btn_mark` 4 B + `Resume` 24 B), `Game_State` 336 -> 392 B. Every hash therefore moves by size alone; the proof separates the layout from the behaviour.

## Golden hashes (proof, per moved hash)

Method (all three scripts and all five recordings): (1) per-frame text dump of EVERY `Fighter` field (reflection, both fighters) except the two new ones, old tree = HEAD `53412d1` in a git worktree vs the new tree; (2) the same dump with the three CTRL switches off: **IDENTICAL for every frame of every script and recording** (so the layout and the ablation plumbing change nothing); (3) each change alone: held-crouch start and clean cancel never trigger in the three goldens (identical); (4) **lockstep**: the OLD trajectory (every tick's full `Game_State` and both pads, recorded from the ablated tree) is replayed one step at a time by the NEW code, so every tick starts from an identical state and a difference can only be that tick's rule.

| Constant | Old | New | Why |
| --- | --- | --- | --- |
| `GOLDEN_KBD_HASH` | `0x6626591fe40ec77` | `0x8c818f34e5151f37` | layout only: 0 of 71 frames differ, lockstep 0 of 142 fighter-ticks |
| `GOLDEN_HASH_900` | `0x1ca0f1345e2e5078` | `0x8e6798163062e162` | lockstep: 5 of 1800 fighter-ticks differ, all one rule (a recovery ends with an Up press in its last 8 frames: old Neutral / Guard / Crouch_Walk / Walk_B / Walk_F, new Pre_Jump), ticks 332 P1, 340 P2, 428 P2, 817 P2, 863 P1. Free-running first divergent index 332 (P1: Attack 26 ends, Up pressed 2 frames earlier, `state` Neutral -> Pre_Jump, `prejump_len` 0 -> 8, `cancel_mark` 306 -> 333); the other 567 frames differ because the jump moves the fighters' paths (positions, facing, then states) |
| `GOLDEN_COMBAT_HASH` | `0xcf8f32bc0962caf5` | `0xfa251f3fab042c5` | lockstep 0 of 1800 fighter-ticks differ in game fields; the one firing (index 362: a Hit_Stun ends with a fresh Up edge, Pre_Jump in both trees) differs only in `P1.cancel_mark` (296 vs 363, the new rule consumes), for 113 frames (362..474), every other field identical for all 900 frames |
| `p1_offence` | `0x1242677d1bfd8b55` | `0xdffebd79e4d6297b` | 3 of 4800: 716 Attack end + Up -> Pre_Jump, 1368 + b,b -> Backdash, 2399 + f,f -> Dash_F; first index 716 |
| `p2_offence` | `0x3f38db8a71133858` | `0x0e358ffd653df857` | 1 of 4800: 1749 Attack end + Up -> Pre_Jump; 42 frames differ, then re-converges |
| `mixed_session` | `0xa7658e3314da81f7` | `0x749f4c8e2b001267` | 6 of 6000: 1095 / 2475 Up -> Pre_Jump, 1538 Hit_Stun end Up -> Pre_Jump, 1648 f,f -> Dash_F, 1802 / 1866 b,b -> Backdash; first index 1095 |
| `tour` | `0x0c522ccf306619aa` | `0xee269782f2f023ba` | layout only: 0 of 8628 fighter-ticks differ |
| `control_feel` (new recording) | `0x545539392c6321c3` (old tree) | `0x3eaa37a3dfc14606` | 12 of 3138, every one an intended effect: f,f / Up / b,b / d,d buffered out of a jab recovery (ticks 270, 344, 412, 480 P1; 933, 1007, 1075, 1143 P2) and the cancelled single of a reserved pair (737, 780, 1400, 1443: Neutral/0 -> Neutral/13 or /43) |

The random sessions lost their one knockdown when their paths moved (17 of 20 states visited), so the new recording `assets/recordings/control_feel.kkkrec` (generated by `scripts/gen_recordings.py`, deterministic) opens with a `d/b+3` knockdown and a roll and then drills every new behaviour for P1 and P2 in the real loop (`make realloop`).

## Control-feel numbers (from the tests, 60 fps)

| Case | Before | After |
| --- | --- | --- |
| `f,f` / `b,b` / `d,d` / `u,u` / `u` pressed in an attack or stun recovery | lost unless pressed on the exit step itself (0 f) | fires on the exit step (0 f latency) if the second press is at most 8 f (133 ms) before the end |
| Same out of a wake move / Bt_Turn / Quick_Back_Roll | lost | same |
| Pair spread | n/a | widest first press 14 f old; 10 f tap window `f,f` `b,b`, 12 f `d,d` `u,u`; at second-press age 8 the widest gap is 6 f |
| Held-crouch move vs a High | hit on frame 1 | whiffs for frames 1..5 (state_frame 0..4), hits from 6 (shallow moves); Lows crush as in ADR 0027 |
| Reserved pair flash | 1 to 2 ticks of Attack + restart from held keys (Guard 8 f lockout again, Run lost, buffers spent) | 1 to 2 provisional ticks, then exactly the state of a fighter that never pressed (state, frame, posture counter, facing, position within 2 units = 0.00003 m, watermark) |
| Cost in a 60-seed random fuzz (600 f x 2 players) | n/a | 161 buffered movements fired out of recoveries (Attack 122, Hit_Stun 39) with all invariants, mirror and rollback intact |

## Remaining lost presses (and why)

1. **Older than the window:** a press more than 8 f before the end of a recovery, or a pair whose first press is more than 14 f old (the 16-frame ring; a 48-tick ring is Phase 6).
2. **Attack presses older than 4 f** (locked); an attack press inside the window still beats a movement press, so a `f,f` pressed before a `1` that is itself pressed 5+ f before the end loses the jab and fires the dash.
3. **Crouch dash `f,n,d,d/f`** out of an attack / stun recovery (roadmap rule, tested).
4. **A held key is not a press:** an `Up` (or `f,f`'s second key) held through the recovery from before the move does not jump (its edge was spent by the attack start / is older than the window); `d` held works (crouch pending counted from the press, `down_held`); a released `d` tap never crouches (movement.md pending window, user rule); a released `d/b` tap and, after an attack, a released `b` tap do nothing.
5. **States without a handover rule:** Sidestep tail (`d,d`, `u` jump, `b` tap), Dash_F tail (`f,f`; `b,b` goes through the ADR 0015 Guard rows), Backdash tail (`b,b`), Sidewalk, Crouch_Dash (partly: chain / dash / sidestep / guard rows only), Jump (airborne), Pre_Jump, Air_Hit, Kd_Bounce and the grounded / roll states (their keys are the wake choices, not buffered movement). Presses made during a roll count only for the last 8 f of the Wake_Stand that follows it.
6. **Two intents in one window:** the first in the priority order fires and consumes the rest (`f,f` before a single `u`, `f,f` before `u,u`).
7. **Position catch-up is exact only for straight motions** (Walk_F / Walk_B / Crouch_Walk / Run): the cancel pays back `ran` ticks of the restored state's motion at the cancel step's direction; a moving opponent can change the direction by a rounding unit.

## Decisions the user may want to change

- `MOVE_BUFFER_FRAMES` 8 (tunable, one constant; 6 = the cancel buffer, up to 14 is the ring limit).
- Which states buffer: Bt_Turn buffers (it could stay a pure lockout); wake moves buffer; Sidestep / Dash_F / Backdash tails do not (a `Dash_F` could chain a second dash, a jump could cancel a Sidestep tail).
- Held `Up` / held `f` through a recovery does not act (edge rule); the alternative is a "held at the end" rule like `recover_free(jump=true)`.
- `CROUCH_START_HURT_FRAMES` 5 follows the pose; making it longer makes the shallow mids stronger against Highs.
- A released `b` tap after an attack recovery stays a plain walk-back tap (Guard only after a stun).

## Tests

`tests/sim/sim_suite_ctrl_test.odin` (23 tests, `make test-cat CAT=ctrl`): every source state x double taps and jump x window edge (8 inside, 9 outside) x P1 / P2; fires exactly once (also `f,f,f`); older presses do not leak; attack beats movement in both directions (spent, and a press past 4 f loses); chord beats movement; double-tap integrity (single f, f-u-f, 13 f apart, a held first d); the ring limit of a pair; defence taps; crouch dash never buffered; airborne does not buffer; determinism, rollback from every step of the window, mirror; chaos; held-crouch hurtbox for 11 crouch-start rows x High / Mid / Low x 13 frames x P1 / P2; no stance memory from a stand or a link; memory cleared with the move; reserved pairs x 6 holds x both orders x gaps 1 and 2 x P1 / P2 against a twin that never pressed (state, frame, posture counter, facing, position, no whiff, no resume); provisional ticks; a partner 3 f later does not cancel; buffered inputs survive the cancel. Extended: `p4` (reserved cancel, chord with no move), `p3` crush (held-crouch frames for every shallow move), `xphase` (the random chains fire 161 buffered movements; the mirror comparison stops at the first live Homing frame at a lateral offset, as `trans2` already did: button 4 tracks one side only, Phase 8 makes it symmetric; buffered sidesteps make that offset reachable in more random runs), `trans` / `trans2` (Bt_Turn and the attack-out table now expect the buffered Up).

## Not judged

Real-time feel (the 8 f window is a number to play with), the render side of the provisional ticks and of the held-crouch squat, and the interaction with Phase 6 `FC` / `WS` and the 48-tick ring.
