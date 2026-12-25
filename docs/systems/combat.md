# System: combat (hit levels, blocking, stun, pushback)

- **Package:** `src/sim/combat.odin` (attack table, volumes, hit resolution), `src/sim/states_combat.odin` (Attack / Hit_Stun / Block_Stun state handlers, ADR 0007), hooks in `src/sim/sim.odin` (`step`, `sanitize`) and `src/sim/push.odin` (`realign_facing`), tests in `tests/sim/sim_suite_block_test.odin` (see [tests.md](tests.md)); render in `src/render/render.odin`.
- **Status:** blocking-only pass built and tested; **Phase 1 built (2026-12-23, [ADR 0019](../decisions/0019-hand-moves.md)): the hand moves on buttons 1 and 2 with directions (nine singles) and four string links;**Crush windows (2026-12-23, [ADR 0027](../decisions/0027-crush-windows-vs-shallow-poses.md)): every Low crushes highs while its squat is visible, the other down moves do not (section 2d);****Phase 3 built (2026-12-23, [ADR 0024](../decisions/0024-hand-foot-strings.md)): fifteen hand + foot strings (rows 33..47), a three-branch list per row with specificity / priority resolution, `branch_gap` delay and fuzzy-guard data (section 2e); **Phase 2 built (2026-12-23, [ADR 0023](../decisions/0023-leg-moves.md)): the leg moves on buttons 3 and 4 (eleven singles, three leg strings, Homing / High_Crush / Forced_Crouch read by the sim); the old graybox Low (button 3) and Absolute (button 4) rows are gone, the knockdown stays reachable through the graybox Absolute `d/b+3` (row 20).** There is **no health, damage or KO** (removed by user decision, 2026-12-22, see the ADR 0006 amendment): the visible outcome of an attack is HIT (hitstun + pushback), BLOCKED (blockstun + pushback) or WHIFF. Model decision: [ADR 0006](../decisions/0006-hit-hurt-and-blocking-model.md). Movement rules: [movement.md](movement.md).
- **Not visually verified** (no window screenshots possible from the agent): text flashes and F1 wireframes are compiled and run for 120 frames without leaks, but their look is unchecked.

## 1. Hit levels and the defence matrix

Levels: **High, Mid, Low, Absolute**. Result of an attack that is in range, by the defender's state when the hit is resolved (the end of the step, after movement):

| Defender state (stance) | High | Mid | Low | Absolute |
| --- | --- | --- | --- | --- |
| Neutral, Walk_F (standing, no back) | HIT | HIT | HIT | HIT |
| **Walk_B** (standing + back held) | **BLOCKED** | **BLOCKED** | HIT | HIT |
| **Guard** (8 f stance from the cancel rows) | **BLOCKED** | **BLOCKED** | HIT | HIT |
| Crouch (`d`, after the 8 f pending) | WHIFF (ducked) | HIT | HIT | HIT |
| **Crouch_Block** (`d/b`) | WHIFF (ducked) | HIT | **BLOCKED** | HIT |
| Crouch_Walk (`d/f`), Crouch_Dash (ADR 0012) | WHIFF (ducked) | HIT | HIT (NOT blocked) | HIT |
| Airborne (Jump, `y` > 0.05 m) | HIT | HIT | WHIFF (jumped over) | HIT |
| Rising, Landing, Run, Pre_Jump, Dash_F, Attack, Hit_Stun | HIT | HIT | HIT | HIT (Absolute: **knockdown**, see below) |
| **Back-turned** (`Bt_Neutral`, `Bt_Walk_Away`, `Bt_Turn`; ADR 0014: the opponent is beyond 122 deg of the facing, so no guard state is reachable even with `b` / `d/b` held) | HIT | HIT | HIT | HIT |
| **Bt_Crouch** (back-turned crouch, cannot crouch-block) | WHIFF (ducked) | HIT | HIT | HIT |
| **Air_Hit** (launched; standing cylinder lifted by `y`) | HIT (recorded, no reaction) | HIT (recorded) | HIT only while `y` <= 5 cm, else WHIFF | HIT (recorded) |
| **Kd_Bounce**, **FUFA / FDFT / FUFT / FDFA** (0.3 m cylinder) | WHIFF | WHIFF | HIT (recorded, no reaction) | HIT (recorded, no reaction) |
| **Wake_Stand**, **Wake_Crouch** (lockouts; standing / crouch cylinder) | HIT (recorded) | HIT (recorded) | HIT (recorded) | HIT (recorded) |
| **Roll_F, Roll_B, Roll_FL/FR (diagonals), Side_Roll_L/R, Quick_Back_Roll, Wake_Backdash rise** (0.3 m cylinder, NOT lockouts: a hit interrupts them) | WHIFF | WHIFF | HIT (Hit_Stun) | HIT (**knockdown** again) |
| **Tech_Roll_L/R** (0.3 m cylinder) | WHIFF | WHIFF | WHIFF for the first `TECH_INVULN_FRAMES` (8), then HIT | WHIFF for the first 8 f, then HIT (knockdown) |
| **Wake attacks** (Wake_Low_Kick, Wake_Mid_Kick, Toe_Kick: 0.3 m volume during startup, standing after; Spring_Kick: 0.3 m for its first 8 f) | WHIFF in the low phase, HIT after | WHIFF in the low phase, HIT after | HIT | HIT |
| Sidestep, Sidewalk, Backdash | geometry only (section 3): evades whatever is out of reach when the move is active | | | |
| Block_Stun | keeps the stance it blocked with (standing: blocks High/Mid, crouch: blocks Low; the other levels hit) | | | |

Rules behind the table:

- **Absolute** is never blocked and ignores stance (hits crouching and jumping targets) but is an ordinary volume: a sidestep, sidewalk, backdash or range makes it whiff.
- Blocking is **state based**. `Walk_B` already means "back held and free", so nothing reads the pad during resolution. `Rising` (after a crouch), `Landing` and `Run` do not guard. **Back-turned fighters cannot guard (ADR 0014, reverses the earlier "no behind-the-back rules" decision):** every level that normally needs a guard state hits; Absolute is unchanged; the moment `Bt_Turn` ends with `b` held the fighter is in Guard facing the opponent.
- A *committed* state (Attack, Dash_F, Backdash, Sidestep ...) does not guard even with back held.
- **Knockdown (ADR 0009):** an unblocked Absolute (the only row with `knockdown`) puts the defender (standing, crouching, airborne, stunned, mid-attack) into `Air_Hit` instead of `Hit_Stun`: knockback along the radial axis, arc, `Kd_Bounce`, lying, `Wake_Stand`. Every state of the loop is a lockout: hits on it are recorded as HIT (attacker `out_kind`) with no reaction, no juggle, no second knockdown. A whiffed Absolute launches nobody. Details and numbers: [grounded.md](grounded.md) section 6b.
- **Interruptions:** a hit or a block interrupts every ground state (movement, Attack, Guard, Rising, Pre_Jump) into `Hit_Stun` / `Block_Stun`. Airborne: the hit is recorded (HIT flash) but there is no reaction, the jump continues (no air stun yet).
- **Stun is a lockout:** movement and attack input is ignored; only the pushback moves the fighter. A hit during `Block_Stun` or `Hit_Stun` is evaluated again (stance for blockstun, restart of hitstun), so frame advantage turns into real combos or pressure.
- **No health, damage or KO.** An unblocked hit = `Hit_Stun` + pushback, a block = `Block_Stun` + pushback, nothing else changes. Nothing can lock a fighter forever: every stun has a finite `stun_len` (<= `STUN_CAP`, sanitized) that counts down, and a re-hit only restarts it to the move's own hitstun / blockstun.

## 2. Attack table (placeholders, all tunable)

`src/sim/combat.odin` (`ATTACKS`, rows are `Move_Def`; the table is also the command table, see 2c). Frame numbers are Tekken-style: the step the button is pressed is frame 1, the first active frame is frame `startup`. Total lockout = startup + active + recovery. Advantage = `startup + stun - total - 1` (verified by `test_integ_atk_frame_advantage_measured` from real steps; the Phase 1 rows by `test_p1_sync_*` and `make framedata`). `src` of the rows: `Jin_TK8` = startup and advantage adopted from the reference list, `Placeholder` = our own number, rows 3..8 are `Graybox`.

| Btn | Move | Level | Start | Active | Recov | Total | Blockstun | Hitstun | On block | On hit | Pushback | Reach | Radius | Max range |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | Jab | High | 10 | 2 | 15 | 27 | 19 | 26 | +1 | +8 | 0.15 m | 0.95 m | 0.35 m | 1.75 m |
| 2 | Right jab | High | 10 | 2 | 17 | 29 | 20 | 29 | 0 | +9 | 0.20 m | 1.00 m | 0.35 m | 1.80 m |
| 3 | Left high kick | High | 14 | 2 | 21 | 37 | 17 | 28 | -7 | +4 | 0.20 m | 1.10 m | 0.35 m | 1.90 m |
| 4 | Right roundhouse | High | 13 | 2 | 24 | 39 | 18 | 37 | -9 | +10 (CH +13, homing) | 0.25 m | 1.15 m | 0.35 m | 1.95 m |
| 5 | Wake low kick | Low | 14 | 3 | 22 | 39 | 12 | 24 | -14 | -2 | 0.20 m | 1.00 m | 0.40 m | 1.85 m |
| 6 | Wake mid kick | Mid | 16 | 3 | 22 | 41 | 14 | 24 | -12 | -2 | 0.30 m | 1.05 m | 0.40 m | 1.90 m |
| 7 | Toe kick | Low | 10 | 2 | 16 | 28 | 10 | 22 | -9 | +3 | 0.10 m | 0.85 m | 0.35 m | 1.65 m |
| 8 | Spring kick | Mid | 14 | 3 | 11 | 28 | 14 | 26 | -1 | +11 | 0.40 m | 1.00 m | 0.40 m | 1.85 m |
| 1 + d/f | d/f+1 Mid left punch | Mid | 13 | 2 | 16 | 31 | 16 | 23 | -3 | +4 (CH +6) | 0.25 m | 1.00 m | 0.40 m | 1.85 m |
| 2 + d/f | d/f+2 Mid right punch | Mid | 15 | 2 | 22 | 39 | 16 | 31 | -9 | +6 (CH +11, launches on CH: Phase 10) | 0.30 m | 1.05 m | 0.40 m | 1.90 m |
| 2 + f | f+2 High poke | High | 14 | 2 | 18 | 34 | 15 | 25 | -6 | +4 | 0.25 m | 1.05 m | 0.35 m | 1.85 m |
| 2 + b | b+2 Backsway right punch | Mid | 15 | 2 | 20 | 37 | 12 | 23 | -11 | 0 | 0.30 m | 1.00 m | 0.40 m | 1.85 m |
| 1 + b | b+1 Backsway left punch | High | 12 | 2 | 17 | 31 | 11 | 22 | -9 | +2 | 0.20 m | 0.95 m | 0.35 m | 1.75 m |
| 1 + d | d+1 Crouch mid punch | Mid | 16 | 2 | 18 | 36 | 13 | 23 | -8 | +2 | 0.20 m | 1.00 m | 0.40 m | 1.85 m |
| 2 + d/b | d/b+2 Ducking mid punch | Mid | 16 | 2 | 20 | 38 | 13 | 19 | -10 | -4 | 0.25 m | 1.00 m | 0.40 m | 1.85 m |
| 2 (after 1) | 1,2 Right (High) | High | 4 | 2 | 17 | 23 | 17 | 26 | -3 | +6 | 0.20 m | 1.00 m | 0.35 m | 1.80 m |
| 1 (after 2) | 2,1 Left (Mid) | Mid | 5 | 2 | 18 | 25 | 18 | 27 | -3 | +6 | 0.20 m | 1.00 m | 0.40 m | 1.85 m |
| 2 (after d/b+2) | d/b+2,2 Right (High) | High | 7 | 2 | 24 | 33 | 15 | 20 | -12 | -7 | 0.25 m | 1.00 m | 0.35 m | 1.80 m |
| 1 (after b+2) | b+2,1 Left (Mid) | Mid | 6 | 2 | 20 | 28 | 14 | 25 | -9 | +2 | 0.20 m | 1.00 m | 0.40 m | 1.85 m |
| 3 + d/b | d/b+3 Absolute (graybox) | Absolute | 40 | 4 | 28 | 72 | n/a (unblockable) | knockdown (`Air_Hit`, see grounded.md) | n/a | knockdown | knockback 0.616 m (replaces pushback) | 1.10 m | 0.45 m | 2.00 m |
| 3 + f | f+3 Left sidekick | Mid | 14 | 2 | 28 | 44 | 15 | 26 | -16 | -5 | 0.30 m | 1.15 m | 0.40 m | 2.00 m |
| 4 + f | f+4 Front thrust kick | Mid | 16 | 2 | 24 | 42 | 19 | 31 | -8 | +4 (launches on CH: Phase 10) | 0.40 m | 1.20 m | 0.40 m | 2.05 m |
| 3 + d | d+3 Crouching low kick | Low | 15 | 2 | 27 | 44 | 16 | 27 | -14 | -3 (high crush f1..44, ADR 0027) | 0.20 m | 1.05 m | 0.40 m | 1.90 m |
| 4 + d | d+4 Right sweep | Low | 16 | 2 | 28 | 46 | 19 | 30 | -12 | -1 (high crush f1..46, ADR 0027) | 0.20 m | 1.10 m | 0.40 m | 1.95 m |
| 4 + d/b | d/b+4 Right low roundhouse | Low | 20 | 2 | 27 | 49 | 17 | 33 | -13 | +3 (CH +13; high crush f1..49, ADR 0027) | 0.25 m | 1.10 m | 0.40 m | 1.95 m |
| 3 + b | b+3 Left knee | Mid | 16 | 2 | 24 | 42 | 21 | 32 | -6 | +5 (crumples on CH: Phase 10) | 0.25 m | 1.00 m | 0.40 m | 1.85 m |
| 4 + b | b+4 Spinning sidekick | Mid | 17 | 2 | 26 | 45 | 22 | 34 | -7 | +5 (ours; reference +15a launch: Phase 10; crumples on CH: Phase 10) | 0.30 m | 1.10 m | 0.40 m | 1.95 m |
| 3 + d/f | d/f+3 Left roundhouse | Mid | 12 | 2 | 22 | 36 | 17 | 28 | -8 | +3 (forced crouch) | 0.25 m | 1.05 m | 0.40 m | 1.90 m |
| 4 + d/f | d/f+4 Right spinning axe kick | Mid | 20 | 2 | 24 | 46 | 27 | 35 | 0 | +8 (forced crouch) | 0.20 m | 1.10 m | 0.40 m | 1.95 m |
| 3 (after d+3) | d+3,3 Left (Mid) | Mid | 8 | 2 | 24 | 34 | 18 | 29 | -9 | +2 | 0.20 m | 1.05 m | 0.40 m | 1.90 m |
| 3 (after d/f+3) | d/f+3,3 Left (High) | High | 8 | 2 | 22 | 32 | 17 | 29 | -8 | +4 (ducked on hit by the forced crouch) | 0.20 m | 1.05 m | 0.35 m | 1.85 m |
| 3 (after f+3) | f+3~3 Stinger (High) | High | 8 | 2 | 22 | 32 | 17 | 33 | -8 | +8 | 0.20 m | 1.05 m | 0.35 m | 1.85 m |
| 3 (after 1) | 1,3 Left (Low) | Low | 9 | 2 | 24 | 35 | 15 | 26 | -12 | -1 | 0.20 m | 1.05 m | 0.40 m | 1.90 m |
| 3 (after 1) | 1,d+3 Left (Low) | Low | 11 | 2 | 25 | 38 | 14 | 25 | -14 | -3 | 0.20 m | 1.05 m | 0.40 m | 1.90 m |
| 4 (after 1,3) | 1,3,4 Right (Low) | Low | 10 | 2 | 26 | 38 | 16 | 32 | -13 | +3 | 0.25 m | 1.10 m | 0.40 m | 1.95 m |
| 2 (after 1,3) | 1,3,2 Right (High) | High | 8 | 2 | 20 | 30 | 14 | 25 | -9 | +2 | 0.20 m | 1.00 m | 0.35 m | 1.80 m |
| 1 (after 1,3,2) | 1,3,2,1 Left (Mid) | Mid | 7 | 2 | 21 | 30 | 14 | 26 | -10 | +2 | 0.20 m | 1.00 m | 0.40 m | 1.85 m |
| 4 (after 1,3,2,1) | 1,3,2,1,4 Right (Mid) | Mid | 9 | 2 | 27 | 38 | 17 | 35 | -13 | +5 | 0.30 m | 1.10 m | 0.40 m | 1.95 m |
| 3 (after 1,2) | 1,2,3 Axe kick (Mid) | Mid | 10 | 2 | 15 | 27 | 18 | 26 | 0 | +8 | 0.25 m | 1.05 m | 0.40 m | 1.90 m |
| 4 (after 1,2) | 1,2,4 Hook kick (High) | High | 9 | 2 | 18 | 29 | 17 | 27 | -4 | +6 | 0.25 m | 1.10 m | 0.35 m | 1.90 m |
| 4 (after 2) | 2,4 Switchblade (High) | High | 8 | 2 | 26 | 36 | 16 | 36 | -13 | +7 | 0.25 m | 1.10 m | 0.35 m | 1.90 m |
| 4 (after 2,1) | 2,1,4 Roundhouse (Mid) | Mid | 9 | 2 | 24 | 35 | 17 | 30 | -10 | +3 | 0.25 m | 1.10 m | 0.40 m | 1.95 m |
| 4 (after d/f+1) | d/f+1,4 Roundhouse (High) | High | 8 | 2 | 23 | 33 | 17 | 36 | -9 | +10 | 0.25 m | 1.10 m | 0.35 m | 1.90 m |
| 3 (after d/b+2) | d/b+2,3 Cascade kick (Mid) | Mid | 10 | 2 | 22 | 34 | 17 | 32 | -8 | +7 | 0.25 m | 1.05 m | 0.40 m | 1.90 m |
| 3 (after d/b+2,2) | d/b+2,2,3 Kick (Mid) | Mid | 10 | 2 | 23 | 35 | 17 | 34 | -9 | +8 | 0.25 m | 1.05 m | 0.40 m | 1.90 m |
| 1 (after 3) | 3,1 Follow-up punch (High) | High | 8 | 2 | 14 | 24 | 16 | 24 | -1 | +7 | 0.20 m | 1.00 m | 0.35 m | 1.80 m |
| 4 (after 3,1) | 3,1,4 Kishin Rekko (Low) | Low | 10 | 2 | 26 | 38 | 16 | 32 | -13 | +3 | 0.25 m | 1.10 m | 0.40 m | 1.95 m |
| 1+2 | 1+2 Median line destruction | Mid | 13 | 2 | 27 | 42 | 16 | 42 | -14 | +12 (reference +12a: launches, Phase 10) | 0.30 m | 1.05 m | 0.40 m | 1.95 m |
| 1+2 + f | f+1+2 Double chamber punch | High | 14 | 2 | 24 | 40 | 21 | 48 | -6 | +21 (reference +21a: launches, Phase 10; the 2nd hit is not modelled) | 0.30 m | 1.05 m | 0.35 m | 1.85 m |
| 1+2 + d/f | d/f+1+2 Two-hand mid | Mid | 17 | 2 | 22 | 41 | 13 | 28 | -12 | +3 | 0.25 m | 1.05 m | 0.40 m | 1.90 m |
| 1+2 + b | b+1+2 Suigetsu strike | Mid | 23 | 2 | 26 | 51 | 17 | 35 | -12 | +6 (punch sabaki window: Phase 8) | 0.25 m | 1.00 m | 0.40 m | 1.85 m |
| 3+4 | 3+4 Double kick | Mid | 16 | 2 | 26 | 44 | 16 | 32 | -13 | +3 | 0.30 m | 1.15 m | 0.40 m | 2.00 m |
| 3+4 + d | d+3+4 Double lift kick | Mid | 15 | 2 | 36 | 53 | 20 | 71 | -19 | +32 (reference +32a: launches, Phase 10; high crush f1..53, Placeholder window) | 0.30 m | 1.10 m | 0.40 m | 1.95 m |
| WS (Rising) + 1 | WS+1 Solar plexus strike | Mid | 13 | 2 | 18 | 33 | 15 | 26 | -6 | +5 (Unbufferable, ADR 0034) | 0.25 m | 1.00 m | 0.40 m | 1.85 m |
| WS (Rising) + 2 | WS+2 Crouching uppercut | Mid | 14 | 2 | 22 | 38 | 13 | 64 | -12 | +39 (launches, Unbufferable, ADR 0034) | 0.30 m | 1.05 m | 0.40 m | 1.90 m |
| WS (Rising) + 4 | WS+4 Rising mid kick | Mid | 11 | 2 | 16 | 29 | 16 | 27 | -3 | +8 (Unbufferable, ADR 0034) | 0.30 m | 1.10 m | 0.40 m | 1.95 m |
| FC + d/f + 4 | FC.d/f+4 Right sweep (2) | Low | 21 | 2 | 34 | 57 | 11 | 39 | -26 | +2 (CH launches, high crush f1..57, Unbufferable, ADR 0034) | 0.20 m | 1.10 m | 0.40 m | 1.95 m |

Row ids (`id`, also the `atk` value): 1..4 the neutral move of each button, 5..8 the wake attacks below, then in table order 9 `d/f+1`, 10 `d/f+2`, 11 `f+2`, 12 `b+2`, 13 `b+1`, 14 `d+1`, 15 `d/b+2`, 16 `1,2`, 17 `2,1`, 18 `d/b+2,2`, 19 `b+2,1`, then the Phase 2 rows 20 `d/b+3` (graybox Absolute), 21 `f+3`, 22 `f+4`, 23 `d+3`, 24 `d+4`, 25 `d/b+4`, 26 `b+3`, 27 `b+4`, 28 `d/f+3`, 29 `d/f+4`, 30 `d+3,3`, 31 `d/f+3,3`, 32 `f+3~3`. The old button-2 Mid is gone (button 2 is the right jab, High); tests that needed "a Mid" use `d/f+1` (row 9).

Rows 5..8 are the **wakeup attacks** (ADR 0010; **built ahead of schedule**, placeholder frame data, tunable): they have no button, they are started from the grounded states by `WAKE_RULES` (sim.md) and live in their own `Fighter_State` (`Wake_Low_Kick`, `Wake_Mid_Kick`, `Toe_Kick`, `Spring_Kick`; `atk` = 5..8 = `wake_attack_id`). Hit / block / stun / pushback / facing lock / one hit per move go through the same `resolve_combat` as the rows above. `Spring_Kick` also moves 1 m along the radial axis. Last `Attack_Row` field: `can_tech` (true for the Absolute only): the knockdown it causes can be teched in the `Kd_Bounce` window.

### 2a. `Move_Def` (Phase 0 data layer, ADR 0017)

`Attack_Row` is now an alias of `Move_Def` (same numbers, rows written with named fields). Fields: `id` (1..47), `name`, `level` (the roadmap's `hit_level`), `damage`, `chip_on_block`, `hitstop` (**data only, always 0, never applied: the game stays health-free and has no hitstop**), `startup`, `active`, `recovery`, `blockstun`, `hitstun`, `ch_hitstun` (0 = same as `hitstun`), `cancel_from_frame` (0 = none; Phase 1: the first frame a string follow-up links, section 2c), `pushback`, `reach`, `radius`, `knockdown`, `orient`, `can_tech`, `flags` (`Move_Flags`; **read by the sim:** `String_Link` (command table), `Homing` (tracking, Phase 2), `High_Crush` (crush window, Phase 2; every Low, ADR 0027), `Forced_Crouch` (Phase 2); **declared only:** `Low_Crush`, `Armor`, `Launches_On_CH`, `Crumple_On_CH`). Phase 2 added `track_left`, `track_right` (the last frame a Homing move still re-aims at a defender on that side) and `crush_from`, `crush_until` (the frames the attacker's own hurt cylinder is crouch height). Phase 3 added `extra: [2]Branch` (`Branch` = `to`, `dir`, `from`, `until`, `prio`; with the primary `link_to` branch `MAX_BRANCHES` = 3, section 2e). Phase 1 added `button`, `dir` (`Cmd_Dir`), `link_to`, `cancel_until_frame` and `source` (`Move_Source`: `Graybox` / `Jin_TK8` / `Placeholder`, the provenance of the numbers; Jin numbers are archetype defaults, retuned per fighter). Not in the struct yet: `left_track_frames`, `right_track_frames` and the `cs` / `js` / `pc` / `parry` windows (Phases 2, 8). The buffers stay `ATTACK_BUFFER_FRAMES` 4 and `CANCEL_BUFFER_FRAMES` 6 with the 16-frame ring (user decision; the roadmap asks 8 f, see roadmap.md decisions). ADR 0035 added `push_pct` (u16, total slide in percent of `pushback`, 0 = 150 for a single, 100 for a string row) and `block_split` (u8, percent of the total the defender takes on block, 0 = 60).

**Frame advantage** is a pure function of the data: `frame_advantage(move, kind, counter := false)` = `(stun - 1) - (active + recovery)`, `stun` = `blockstun` for `.Blocked`, `hit_stun_length(move, counter)` for `.Hit`; the hit frame is frame 1 of the stun, so the same number as `startup + stun - total - 1`. It is checked against the real sim (first step the attacker is free minus the first step the defender is free) by `test_p0_sync_frame_advantage_matches_the_real_sim` and printed, with the measured value, in section 10.6 of movement.md (`make framedata`, 0 FAIL).

**Counter-hit:** a hit (not a block) that lands while the defender is inside the STARTUP of its own attack (`state_frame + 1 < startup` of its live row, wake attacks included) is a counter-hit. It is decided in the first pass of `resolve_combat` from the same snapshot as everything else, so a same-frame trade (both first active frames on one step) is NOT a counter-hit and stays symmetric. The mark is stored in `Fighter.block_stance` of the defender's `Hit_Stun` (`STANCE_COUNTER_HIT` = 2; `block_stance` was Block_Stun only, so no new field, no layout change, `is_counter_hit(f)` reads it) and ends with the stun. Effect: `hit_stun_length(row, true)` = `ch_hitstun` when it is set, else `hitstun`. `d/f+1` (25 f, +6 on CH), `d/f+2` (36 f, +11 on CH, flag `Launches_On_CH`: the launch is Phase 10, only the hitstun applies today), `4` (40 f, +13) and `d/b+4` (43 f, +13) have a `ch_hitstun`; every other row has 0 (`f+4` declares `Launches_On_CH`, `b+3` / `b+4` `Crumple_On_CH`, no CH hitstun invented), so a counter-hit there only sets the flag.

**One hit per move:** `has_hit` is set on the first connect and the resolver skips an attacker with `has_hit = 1`, so the 3 or 4 active frames never hit twice (`test_p0_happy_multi_frame_active_window_hits_once`).

**Stun exit (ADR 0017, user decision 2026-12-23):** `stun_update` ends through the shared `recover_free` helper: b -> `Guard` (8 f lockout, it was `Walk_B`), d/b -> `Crouch_Block`, d -> `Crouch`, f -> `Walk_F`, nothing -> Neutral, all on the exit step itself (zero dead frames, `make transitions` shows no flag). The old `STUN_RECOVER_FREE` switch is removed.

Two more columns of `Attack_Row`: `knockdown` (bool; only the Absolute) and `orient` (grounded state the victim ends in, relative to the attacker; Absolute = `FUFT`). The row's `hitstun` / `pushback` are unused while `knockdown` is set.

Max range = reach + radius + 0.45 (hurt radius), centre to centre. Spawn gap is 4 m, so nothing connects until someone walks in (walk speed 0.045 m/f).

Buttons: sim `Button.B1..B4` = 1..4 (`1` = left punch, `2` = right punch, `3` = left kick, `4` = right kick). P1 `U I J K`, P2 numpad `7 8 4 5` (`src/main.odin:40-47`; the key latch keeps one-frame taps). Attack inputs are press edges only (a held button fires once), never directions, and never count towards a double-tap.

**Starting an attack:** the move is picked by the button and the direction held on the press-edge frame (section 2c); from Neutral, Walk_F, Walk_B, Crouch, Crouch_Block (and Sidewalk/Run-stop frames that fall back to Neutral). A press up to `ATTACK_BUFFER_FRAMES` (4) frames before the fighter becomes free (end of Rising, Guard, Attack, stun) still starts the move on the first free step; older presses are lost. Ignored in Sidestep, Sidewalk (held), Dash_F, Run, Backdash, Pre_Jump, Jump, Rising/Guard/stun (until free). If two buttons are buffered the newest press wins, ties go to the lower button. Starting an attack consumes the cancel buffer (`consume_inputs`). Attacks cancel into nothing except their own string follow-up (section 2c).

### 2c. Hand moves, command table and strings (Phase 1, [ADR 0019](../decisions/0019-hand-moves.md))

**Command table.** `ATTACKS` is also the command table: each row has `button` and `dir` (`Cmd_Dir`: Neutral, F, B, D, DF, DB, relative to the fighter). `move_for_command(button, dir)` returns the row with that button and exactly that direction, else the neutral row of the button (id 1..4). The direction is the canonical pad (ADR 0018: `f+b` and `u+d` are neutral) of the frame of the newest unconsumed press edge inside the 4 f attack buffer, so a direction that arrives after the button does not change the move. `u`, `u/f`, `u/b` and every direction without a move for that button give the neutral move (every direction has a move on buttons 3 and 4):

| Button | n | f | b | d | d/f | d/b |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | `1` Jab | `1` (no f+1) | `b+1` | `d+1` | `d/f+1` | `1` (no d/b+1) |
| 2 | `2` Right jab | `f+2` | `b+2` | `2` (no d+2) | `d/f+2` | `d/b+2` |
| 3 | `3` High kick | `f+3` | `b+3` | `d+3` | `d/f+3` | `d/b+3` (graybox Absolute) |
| 4 | `4` Roundhouse | `f+4` | `b+4` | `d+4` | `d/f+4` | `d/b+4` |

Priority (roadmap input priority): the attack rule is still the first ground rule, so a button beats every movement input; among attacks the exact direction beats neutral. Starting states are unchanged (Neutral, Walk_F, Walk_B, Crouch, Crouch_Block, Crouch_Walk), so `d/b+2` from `Crouch_Block`, `d/f+1` from `Crouch_Walk` and `d+1` from `Crouch` all work.

**Strings.** A starter row (`1`, `2`, `b+2`, `d/b+2`) has `link_to` (the follow-up row, flag `String_Link`) and a window `cancel_from_frame` .. `cancel_until_frame` (frame numbers, entry step = 1):

| String | Starter window | Follow-up button | Link row |
| --- | --- | --- | --- |
| `1,2` (High, High) | `1`: f12 .. f20 (total 27) | `2` | 16 |
| `2,1` (High, Mid) | `2`: f12 .. f22 (total 29) | `1` | 17 |
| `d/b+2,2` (Mid, High) | `d/b+2`: f18 .. f28 (total 38) | `2` | 18 |
| `b+2,1` (Mid, Mid) | `b+2`: f17 .. f29 (total 37) | `1` | 19 |
| `d+3,3` (Low, Mid) | `d+3`: f18 .. f30 (total 44) | `3` | 30 |
| `d/f+3,3` (Mid, High) | `d/f+3`: f15 .. f26 (total 36) | `3` | 31 |
| `f+3~3` (Mid, High) | `f+3`: f16 .. f19 (total 44, the 4 f slide window) | `3` | 32 |

Rules (tests `test_p1_*`): a press of the follow-up button (pressed up to 4 f before the window opens, or at any frame inside it) starts the link row on the first frame of the window it can; the link starts its OWN startup, hit level, active frames, recovery, block / hit stun and pushback, so its advantage is measured from the link (`make framedata` rows 16..19). The window opens only after the starter's active frames (so the starter's one hit is always resolved or whiffed first) and closes before the starter ends. The press is spent when the link starts, so it fires once and a held button does not repeat; the link has its own `has_hit` (one hit per move instance, two hits in a string). **A whiffed starter still links** (a string is a button timing, not a hit confirm); **a blocked starter links** (the defender in blockstun is re-stunned with the link's numbers); a starter interrupted by a hit is gone (no link); a starter that recovered past its window does not link, the late press is an ordinary press (neutral move of that button, never a link row). The defender is not guaranteed to be stunned when the link hits (it is a string, not a combo; frame traps depend on the numbers).

### 2d. Leg moves, homing, crush, forced crouch (Phase 2, [ADR 0023](../decisions/0023-leg-moves.md))

Buttons 3 (left kick) and 4 (right kick) use the same command table as the hands (section 2c): rows 3, 4 and 21..29 are the singles, 30..32 the leg string links, row 20 the graybox Absolute. Numbers are the Jin TK8 archetype defaults where the reference list has a row (`source = Jin_TK8`: startup and block / hit advantage equal the reference, active and recovery are ours), our own otherwise (`Placeholder`: `b+4` hit advantage, `d+3,3`, `d/f+3,3`).

- **Homing (`4`).** Flag `Homing` plus `track_left` = 15 (`track_right` = 0). On every step the hit volume of a Homing move is evaluated, its centre is re-aimed from the attacker at the defender's CURRENT ground position (same reach, same radius, same band) when the defender is on a tracked side and the frame is `<= track_*`. Side = sign of `cross(face, defender - attacker)`: positive = the attacker's LEFT (the rig's `left` axis); a defender straight ahead needs no tracking. It never extends the range (the sphere keeps `reach + radius + 0.45` from the attacker) and never changes the level, so the 4-level matrix is untouched. Honest limit: the attacker's facing is re-aimed at the press and locked, and a sidestep moves about 0.05 m per frame, so no sidestep can leave a 13 f volume today; the effect is tested by direct placement (a defender 0.9 m to the side during the startup) and matters for longer homing moves later (Phase 8 adds the parry / sabaki and per-move tracking tables).
- **High crush (every Low, [ADR 0027](../decisions/0027-crush-windows-vs-shallow-poses.md)).** Flag `High_Crush` plus the window `crush_from .. crush_until`, Tekken frame numbers, source `Placeholder` (the reference has none), measured from the render pose (head top below the High band 1.2 m): `d+3` 1..44, `d+4` 1..46, `d/b+4` 1..49 (the squat is held to the end of the move), the string lows from a stand `1,3` 6..26, `1,d+3` 6..29, `1,3,4` 1..29, `3,1,4` 6..29, and the one-frame carry-over of the squat into the Mid link `d+3,3` (1..1) and the High link `1,3,2` (1..1). A string link row has its OWN window: it is entered through `start_attack`, so `atk` is the link row and `state_frame` counts from the link. **Not crushers (standing cylinder, a High hits them, shallow half-squat pose): `d+1`, `d/b+2`, `d/f+1..4`, the graybox `d/b+3`.** A High therefore cannot punish a blocked `d+3` / `d+4` / `d/b+4` (Mids and Lows can). Inside the window the ATTACKER's hurt cylinder is crouch height (1.0 m, `in_high_crush`), so a High that reaches it whiffs by geometry (it is the existing duck rule), a Mid or Low still connects and interrupts the move. Low crush (jump) and power crush stay Phase 8.
- **Forced crouch (`d/f+3`, `d/f+4`).** Flag `Forced_Crouch`: a HIT (never a block) leaves the victim in a `Hit_Stun` with bit `STANCE_FORCED_CROUCH` (1) of `block_stance` (bit 2 = `STANCE_COUNTER_HIT`, both can be set, `STANCE_HIT_MAX` 3). While it lasts the victim's hurt cylinder is crouch height and the rig folds into the crouch pose, so a High follow-up whiffs and a Mid hits; the mark ends with the stun (no new field). Consequence for `d/f+3,3` (Mid, High): the High second kick is ducked on hit and only connects on block (a blockstring mixup); `make framedata` prints its hit columns as `n/a (ducked)`.
- **The graybox Absolute (`d/b+3`, row 20)** is the old button-4 row unchanged (40 f startup, knockdown `FUFT`, techable) so every knockdown test, the kd chaos and the wake tests still prove ADR 0009; it is NOT a Jin move and goes away when Phase 6 / 8 provide real launchers and unblockables. Tests reach it through `ROW_ABS`, `ABS_PAD_P1` and `move_input(20)`; `ROW_LOW` (row 25, `d/b+4`, the slowest low) replaces the old graybox Low in the level-matrix tests.
- **Strings.** `d+3,3` (Low, Mid: block the low and the mid hits), `d/f+3,3` (Mid, High), `f+3~3` (Mid, High, built as the same link mechanism with a 4 f window = the slide input; a press outside the window is the plain `3`). Rules of 2c apply unchanged (a whiffed starter still links, one hit per move instance, the press is spent).

**Not built (documented):** `WS+1` / `WS+2` / `WS+4` (out of the crouch rise window, Phase 6; `Rising` ignores attack presses), the `d/f+2` / `f+4` counter-hit launches and the `b+3` / `b+4` CH crumple (Phase 10, flags only), chords (built in Phase 4, section 2f), hit levels `sl` and throw (Phases 6 and 9).

### 2e. Hand and foot strings, branches (Phase 3, [ADR 0024](../decisions/0024-hand-foot-strings.md))

Rows 33..47 (all `String_Link`) are the mixed-limb strings: `1,3` `1,d+3` `1,3,4` `1,3,2` `1,3,2,1` `1,3,2,1,4` `1,2,3` `1,2,4` `2,4` `2,1,4` `d/f+1,4` `d/b+2,3` `d/b+2,2,3` `3,1` `3,1,4`. `Jin_TK8` source: `1,3`, `1,3,4`, `2,4`, `2,1,4`, `d/f+1,4`, `d/b+2,3`, `3,1`, `3,1,4` (startup and block / hit advantage equal the reference); `Placeholder`: `1,d+3`, `1,3,2`, `1,3,2,1`, `1,3,2,1,4`, `1,2,3`, `1,2,4`, `d/b+2,2,3` (the reference hits of `1,2,3` / `1,2,4` / `d/b+2,2,3` are launches or knockdowns, Phase 10).

- **Branches.** A row has the primary branch (`link_to`, `cancel_from_frame` .. `cancel_until_frame`, neutral) plus up to two `extra` branches (`Branch`: `to`, optional `dir`, `from`, `until`, `prio`). Link rows can hold branches themselves, which makes the 3, 4 and 5 hit chains. Each branch is a frame window of its own.
- **Which branch fires (`pick_branch`).** The newest unconsumed press edge of the branch button inside the 4 f attack buffer, with the direction held on that frame. A directed branch needs that direction, a neutral branch accepts any. Score = specificity (directed +1000) - `prio` x 10 - slot, highest wins: `1,d+3` beats `1,3` when `d` was held on the press, `1,3` otherwise; equal specificity goes to the lower `prio`, then the lower slot. The press is consumed on start, so a buffered press fires once and a held button never repeats a string.
- **Guaranteed on hit, gaps on block (data, `branch_gap`).** `gap = n + link.startup - (parent.startup + stun + 1)` for a press at string frame `n`. `<= 0` = the follow-up lands while the defender is locked. Every branch is `<= 0` on hit over its whole window (a hit string is guaranteed) and `<= 0` at the window start on block (true blockstring); later presses on block leave `gap` free frames (fuzzy guard / delay: the defender can act, interrupt or duck a High). Tested against the real sim.
- **Whiff and hit.** A whiffed starter still branches (Phase 1 rule); a hit starter loses nothing; link rows are never entered from a neutral press, only through their parent.
- **Render.** Link rows snap their strike earlier (`strike_phase` link mode) and a Low link from a standing starter takes the crouch pose; the `d+3,3` kneel-to-kick pop shrank (knee 0.22 -> 0.18 rad / tick, kick foot 0.53 -> 0.30 m / tick). The pelvis rise itself is inherent to the move.

### 2f. Chords (Phase 4, [ADR 0028](../decisions/0028-chords.md))

Rows 48..53: `1+2` (i13 Mid, -14 / +12), `f+1+2` (i14 High, -6 / +21, one hit), `d/f+1+2` (i17 Mid, Placeholder), `b+1+2` (i23 Mid, -12 / +6, sabaki deferred to Phase 8), `3+4` (i16 Mid, Placeholder), `d+3+4` (i15 Mid, -19 / +32, one hit, `High_Crush` 1..53 Placeholder window). `1+2`, `f+1+2`, `d+3+4` carry `Launches_On_Hit` (flag only, Phase 10).

- **Window.** `CHORD_WINDOW_FRAMES` 2: two edges of `1`+`2` (or `3`+`4`) at most 2 frames apart, either order, are the chord; 3 apart are two presses. The chord replaces a single still in its startup with no dead frame, and beats a string link (pressed inside an open link window it starts at once). It never double-fires and a held pair never repeats.
- **Inert.** `1+3`, `2+4` (throws, Phase 9), `1+4`, `2+3` (Heat Burst, Phase 13) and the stance chords `d/b+1+2`, `b+3+4`, `f+3+4` start nothing and fire no single. If the partner arrives 1-2 frames late the single shows 1-2 ticks of Attack state with no volume (`attack_provisional(f)` tells the render side which ticks), then the fighter is taken back to exactly the state it was in (ADR 0031, section 2g): same state, frame count, crouch posture, facing and position, no whiff, no dead frame.
- Tests: `sim_suite_p4_test.odin`, 25 tests, `make test-cat CAT=p4`.

### 2b. Invulnerability and volumes of the wake states (ADR 0010, decisions 5 and 6 of grounded.md)

By geometry wherever possible: `is_low_body` states (rolls incl. the diagonals Roll_FL / Roll_FR, tech rolls, `Quick_Back_Roll`, `Wake_Backdash` for `state_frame` < 10, `Spring_Kick` < 8, wake low / mid / toe kick while `state_frame + 1 < startup`) use the grounded 0.3 m hurt volume, so High and Mid pass over and Low / Absolute still hit. The only explicit flag is `is_invulnerable`: tech rolls hit nothing for `state_frame < TECH_INVULN_FRAMES` (8, tunable) against every level, including Low and Absolute. After the low phase the wake attacker has the standing volume again.

## 3. Geometry

- **Hit volume** (only during the active frames): vertical cylinder, centre = attacker `pos + face * reach` (face is locked at the start of the move), radius `radius`, height band by level (`combat.odin:13-20`): High 1.20-1.70 m, Mid 0.60-1.30 m, Low 0-0.05 m, Absolute 0-1.70 m.
- **Hurt volume**: cylinder at the defender's `pos`, radius `PUSHBOX_RADIUS` 0.45, from `y` to `y + 1.80` (standing, airborne, `Air_Hit`, `Wake_Stand`), `y + 1.00` (Crouch, Crouch_Block, crouch Block_Stun) or `y + 0.30` (`HURT_GROUND_H`: `Kd_Bounce` and the four grounded states; High and Mid bands start at 1.20 / 0.60 so they whiff by geometry, Low and Absolute reach it).
- **Crouch start (ADR 0031):** a move started from a held crouch (`Crouch`, `Crouch_Block`, `Crouch_Walk`, `Crouch_Dash`; `Fighter.resume.from`) has the crouch cylinder (1.00 m) for its first `CROUCH_START_HURT_FRAMES` 5 frames (`state_frame` 0..4), so a High whiffs there; afterwards the crush window of a Low / the standing cylinder of the shallow mids (ADR 0027). A stand start, a string link and `Rising` starts have no such memory.
- **Hit** = vertical bands overlap AND horizontal distance between the centres <= `radius + 0.45` (integer compare of squared raw values, no sqrt).
- Consequences: High (1.20+) whiffs over a crouch (top 1.00); Mid (0.60-1.30) hits a crouch; Low (<= 0.05) whiffs once the feet are above 5 cm (any airborne frame after the takeoff frame); lateral offset beyond `radius + 0.45` (0.80-0.90 m) whiffs.
- **Evasion measured** (tests, defender starts moving on the step the attacker presses): Sidestep (18 f arc, ~1 m) evades Low and Absolute but not the jab or Mid (they are active before the arc is wide enough, 0.5-0.7 m); Sidewalk after a sidestep evades Low and Absolute; Backdash evades all four (retreat 0.09 m/f outranges every move). Walk_B at the wall blocks; Walk_B in open space can outrange a slow move, which is why the matrix tests pin the defender to the wall.
- **Pushback (ADR 0035, switch `PUSHBACK_FEEL`)**: an eased slide along the radial axis (away from the opponent), `ceil(push_left / 3)` per step clamped to 0.008 .. 0.08 m (about 8 frames for a jab, 15 for `f+4`, always inside the stun). Total = `pushback x push_pct` (default 150 %, 100 % for a string row, capped 1 m). A hit: the defender takes all, the attacker does not move. A block: the defender `block_split` % (default 60), the attacker the rest (40), the attacker slides only while it is in its move. At a wall a defender that could not slide hands 50 % of the shortfall to the attacker. The pushbox solver and arena clamp are unchanged. Frame data is untouched. Old behaviour (constant `PUSH_SPEED` 0.05 m, defender only) with `-define:PUSHBACK_FEEL=false`. Tests: category `pb`; sheets `pb_*` presets.

### 2h. Stance rows: WS and FC attacks, 48-tick ring (Phase 6a, [ADR 0034](../decisions/0034-stance-attacks-hist48.md))

- **Rows 54..57** carry `Move_Def.stance` (`Any`, `Full_Crouch`, `Rising`). `move_for_command(button, dir, stance, buffered)` tries a stance row first, then the plain rows. `press_stance` reads the fighter: Rising = `Rising`; a crouch held `FULL_CROUCH_FRAMES` 11 ticks past the pending window = `Full_Crouch`.
- **WS** (`Rising`, the 7 f window after releasing a full crouch): `WS+1` / `WS+2` / `WS+4` (rows 54..56, Mid). **FC** (`Full_Crouch`): `d/f+4` (row 57, Low, whole-move high crush). The reference has no FC `d/b` row, so none was built.
- **`Unbufferable`** (`Move_Flag`): the row cannot start from a press buffered during recovery or stun (`Fighter.free_mark` = history tick of the last non-actionable to actionable change). All four rows carry it.
- **Rising attack** (`RISING_ATTACK`, default on): a press during Rising starts the stance row, or the plain row if none matches. Before 0034 a Rising press was lost.
- **Hurt cylinder:** a move started from Rising keeps the crouch cylinder until `CROUCH_START_HURT_FRAMES` ticks after the release.
- **48-tick ring** (`Fighter.input_hist48`): same canonical pad as the 16 ring; queries `hist48_input`, `dir_pressed_at48`, `dir_hold_ticks`, `dir_hold_ticks_at`, `neutral_ticks_at`, `press_ago48`.
- Tests: `sim_suite_p6a_test.odin`, 29 tests, `make test-cat CAT=p6a`.

### 2g. Control feel (ADR 0031)

- **Buffered movement:** `f,f`, `b,b`, `d,d`, `u,u` and a single `u` pressed up to `MOVE_BUFFER_FRAMES` 8 frames before an attack recovery, Hit_Stun / Block_Stun, a wake move or Bt_Turn ends fire on the exit step (once, consumed). A buffered attack press (4 f, chord included) wins over them. The crouch dash motion is never buffered out of a recovery. After a stun a released `b` press is a Guard. Details, states and remaining lost presses: [ADR 0031](../decisions/0031-control-feel-buffered-movement-crouch-start-clean-cancel.md), [movement.md](movement.md) section 24.
- **Stance memory:** `Fighter.resume` (`from`, `frame`, `hold_age`, `mark`, `face`, Attack only) = the state the move started from; `btn_mark` = attack-button presses spent by a cancelled single.
- Tests: `sim_suite_ctrl_test.odin`, 23 tests, `make test-cat CAT=ctrl`.

## 4. Data added to `Fighter` (all 4 bytes)

`atk` (the move row while in Attack: 1..4 or 9..32, the wake row in a wake attack state, else 0), `has_hit` (1 = this move already connected), `stun_len` (frames of the current stun, entry step included), `block_stance` (0 stand / 1 crouch in Block_Stun; Hit_Stun bits: `STANCE_FORCED_CROUCH` 1, `STANCE_COUNTER_HIT` 2), `push_left` (Fixed), `out_kind` (`Hit_Kind` of this fighter's last attack: 1 hit, 2 blocked, 3 whiff), `out_level`, `out_frame` (`hist_n` when recorded; render flash age). Knockdown adds `kd_orient` and `kd_stay` (see [grounded.md](grounded.md)). `Fighter` = 192 B, `Game_State` = 392 B (see [sim.md](sim.md); ADR 0031 added `btn_mark` and `resume`). Public API: `ATTACKS`, `Move_Def`, `Move_Flags`, `frame_advantage`, `hit_stun_length`, `is_counter_hit`, `is_forced_crouch`, `in_high_crush`, `attack_row`, `attack_button`, `attack_total`, `attack_active`, `attack_volume`, `hurt_volume`, `guard_kind`, `guard_blocks`, `Hit_Level`, `Hit_Kind`.

## 5. Resolution order (inside `step`)

update fighters (states, attack start, stun expiry) -> displacement (+ pushback) -> pushbox / arena -> **`resolve_combat`** -> `realign_facing`. `resolve_combat` first decides both directions from the same snapshot (`hit_connects` + `guard_kind`), then applies attacker bookkeeping (`has_hit`, `out_*`) for both, then defender reactions for both (stun, pushback). Therefore trades hit both fighters, a defender interrupted mid-attack loses the move, and swapping the players gives the mirrored result. A move that reaches its last frame without connecting records a Whiff (`out_kind = 3`). A move interrupted by a hit records nothing.

## 6. Tests (`tests/sim/sim_suite_block_test.odin`, 42 tests; Phase 2: `sim_suite_p2_test.odin`, 40 tests, `make test-cat CAT=p2`; Phase 3: `sim_suite_p3_test.odin`, 25 tests, `make test-cat CAT=p3`)

`make test-cat CAT=block` = the 19 `test_block_*` tests; `make test-cat CAT=atk` = all 42 combat tests across categories.

| Category | New | What |
| --- | --- | --- |
| block | 19 | full 4 levels x 11 stances matrix (Standing, Standing_Back, Crouch, Crouch_Block, Airborne, Guard, Rising, Run, Sidestep, Crouch_Walk, Backdash) incl. hit / blocked / whiff checks; role-swap symmetry of the whole matrix; Absolute never blocked; High ducked; Low-vs-airborne boundary (`y` = 0, 5 cm, +1 raw, 0.5 m); crouch pending still standing; whiff by range (+-1 cm of max range, all 4); whiff by sidestep / sidewalk / backdash; facing locked during Attack; contact step = startup; hitstun frame counts per move; blockstun frame counts + no chip + stance; stun is a lockout; pushback exact and radial (hit and block); pushback at the wall; one hit per move (ground and air); simultaneous trade symmetric; hit interrupts the slower move; stance kept during blockstun |
| happy | 5 | start from Neutral/Walk_F/Walk_B/Crouch/Crouch_Block, buttons map to rows (P1 and P2), lockout length = total, held button fires once, buffer window 0..4 ok / 5+ lost |
| sad | 3 | ignored in 12 committed states, attack buttons are not directions, a dash right after an attack still works |
| poison | 2 | 15 corrupted combat-field mutations x P1/P2/both x 4 seeds, all 16 raw bits every frame (== masked run) |
| zero | 1 | un-`init`ed state with attack input |
| chaos | 3 | fuzz with attacks: invariants every frame (and reaches Attack/Hit_Stun under the fuzz); mirror symmetry of the whole combat state every frame; a fighter whose opponent never attacks is never stunned |
| sync | 3 | two runs identical, rollback equivalence from 6 snapshot points with attacks in the script, script really contains combat |
| smoke | 3 | combat golden hash, combat states reachable (hit, block), table sanity |
| integ | 3 | real Sidestep -> Guard cancel blocks a jab, pressure string at the wall (High/Mid blocked, Low and Absolute connect, hit / block result per move), frame advantage measured from real steps equals the formula |

Movement tests never see attacks: the shared `Fuzzer` masks the four attack bits unless `attacks = true`. `check_invariants` now also checks `atk`/`has_hit` consistent with the state, stun/push/out ranges.

Golden hashes (why they changed, blocking-only pass): `GOLDEN_HASH_900` `0x5e35bb718e6ab240` -> `0x632e158e47c2f3da`, `GOLDEN_KBD_HASH` `0xbd7e6ff900201177` -> `0xa918e557069d6d7f`, `GOLDEN_COMBAT_HASH` `0x9150f5069fce5cd2` -> `0xd4fcf391b2e8b9cc`. Only cause: `health` and `out_dmg` were removed from `Fighter` (164 -> 156 B), so the hashed bytes shrank. Behaviour is unchanged: a field-by-field hash over every remaining field (frame, rng, pos, y, face, state, state_frame, all counters, input ring, combat fields) is identical before and after for all three scripts, and the final positions / states / frame counters match. (Earlier history: layout 128 -> 164 B plus the script's `{Right, B1}` starting attacks.)

Knockdown loop tests (`tests/sim/sim_suite_kd_test.odin`, 35 tests, `make test-cat CAT=kd`): exact frame counts of the whole loop (standing / crouching / airborne defender), arc numbers, orientation per row and via `force_knockdown`, bounce window, stay-down timer, grounded hurt matrix, lockouts (all 256 input masks change nothing, no juggle), radial knockback for P1 and P2, pushbox / arena while grounded, sad cases (block, sidestep, backdash, other buttons, button spam), corrupted `kd_orient` / `kd_stay` / `y` clamps, finite-timer proofs, zero state, chaos with Absolute (invariants, every state reachable, mirror), rollback inside a knockdown, harness determinism. The fuzz scripts of the old golden never land an Absolute, so their results are unchanged; the other fuzz tests now produce knockdowns (about 5000 per 2M-frame `make fuzz`).

## 7. Tunable constants

| Constant | Now | File:line | If you raise it |
| --- | --- | --- | --- |
| `ATTACKS` rows | table above | `src/sim/combat.odin:79` | per move: startup/active/recovery, stun, pushback, reach, radius |
| `ATTACK_BUFFER_FRAMES` | 4 | `src/sim/combat.odin:7` | Attack presses are remembered longer through lockouts |
| `PUSH_SPEED` | 0.05 m/f | `src/sim/combat.odin:8` | Only the old (`PUSHBACK_FEEL=false`) slide |
| `PUSH_PCT_DEFAULT` / `PUSH_PCT_STRING` | 150 / 100 % | `src/sim/combat.odin` | Longer slides; strings above 100 % stop connecting (no forward step yet) |
| `BLOCK_SPLIT_DEFAULT` | 60 % | `src/sim/combat.odin` | The defender slides more, the attacker less on block |
| `PUSH_DIV` / `PUSH_MAX` / `PUSH_MIN` | 3 / 0.08 m / 0.008 m | `src/sim/combat.odin` | Faster start / harder snap / shorter tail of the slide |
| `WALL_SHARE_PCT` | 50 % | `src/sim/combat.odin` | The attacker gets pushed back more at a wall (punish floors at risk above ~50) |
| `HURT_STAND_H` / `HURT_CROUCH_H` | 1.80 / 1.00 m | `src/sim/combat.odin:10-11` | Taller hurt volume; crouch above 1.20 would stop ducking High |
| `HURT_GROUND_H` | 0.30 m | `src/sim/combat.odin:12` | Above 0.60 Mid would hit a downed body, above 1.20 High too |
| knockdown numbers | see [grounded.md](grounded.md) 6b | `src/sim/fighter.odin:54-59` | arc height / flight, knockback, bounce, stay-down, rise |
| `BAND_*` (High 1.20-1.70, Mid 0.60-1.30, Low 0-0.05, Abs 0-1.70) | see file | `src/sim/combat.odin:14-21` | Which stance a level reaches; `BAND_LOW_HI` larger = Low hits the first airborne frames |
| `STUN_CAP` | 120 | `src/sim/combat.odin:9` | Sanitize bound only |
| `FLASH_FRAMES` | 45 | `src/render/render.odin:379` | Render: how long HIT / BLOCKED / WHIFF text stays |

## 8. Play-test checklist (blocking), run `make run`, F1 on for wireframes

Two players at the keyboard (or one controlling both). `1` jab High, `2` right jab High, `d/f+1` (hold d + f, press `1`) Mid, `d/b+4` (hold d + b, press `4`) Low, `d/b+3` the graybox Absolute (Phase 2 moved them off the plain buttons: `3` / `4` are the high kicks now, see 8d). Walk into range (< 1.7 m).

1. [ ] Defender holds nothing: every button hits. Text "HIT HIGH" shows at the top, the fighter flashes white and is locked (26 / 29 / 33 f for `1` / `2` / `d/b+4`, 40 f for `d/b+3`) and slides back.
2. [ ] Defender holds **back** (walk away), you press `1`: "BLOCKED HIGH", cyan tint, a small slide back.
3. [ ] Same with `d/f+1` (Mid): blocked, bigger slide.
4. [ ] Defender holds back, you press `d/b+4` (Low): it HITS.
5. [ ] Defender holds **d/b**, you press `d/b+4`: BLOCKED.
6. [ ] Defender holds d/b, you press `d/f+1`: it HITS (crouch guard does not stop Mid).
7. [ ] Defender holds d/b (or plain `d` for 8 f), you press `1` or `2`: WHIFF (the jab passes over; the red volume is above the green one in F1).
8. [ ] Defender crouches with plain `d`, you press `d/f+1` or `d/b+4`: both hit.
9. [ ] Defender jumps (`u`) and you press `d/b+4` while he is up: WHIFF; press `1` or `d/f+1`: hit.
10. [ ] Press `d/b+3`: nothing happens for ~0.7 s (40 f) then a hit (Absolute, 40 f hitstun); a defender holding back or d/b still gets hit.
11. [ ] Defender sidesteps (`u,u`) right after you press `d/b+3`: WHIFF (volume misses sideways). Same with a backdash (`b,b`).
12. [ ] Defender sidesteps right after you press `1`: the jab usually still hits (too fast); note if that feels wrong.
13. [ ] Trade: both press `1` together: both get the HIT flash and both are stunned.
14. [ ] You press `d/f+1`, defender presses `1`: the jab lands first, your Mid never comes out.
15. [ ] After a blocked/hit jab you act first: press `1` again right as you recover (buffered up to 4 f early); on hit it connects before he can move (+8).
16. [ ] Hold an attack key: only one attack, no auto-repeat.
17. [ ] Mash `1` at the opponent in Guard / Rising: the press fires the moment you become free (4 f buffer).
18. [ ] F1: green cylinders = hurt volumes (light blue while guarding), red cylinder only during active frames, stats line shows last HIT / BLOCKED / WHIFF, level.
19. [ ] Pushed against the wall: no fighter leaves the arena.

18b. [ ] (ADR 0022) Hold `b` out of a block: press `1` or `d/b+2` at once, the counter comes out (Guard is no longer an attack lockout). `f+2` and `1` from a run with `f` held start on the press. `b+1` / `d+1` out of a backdash or sidestep come out, not a guard.

### 8b. Knockdown loop (play-test, `make run`, F1 on)

1. [ ] Press `3` (P1 = default target): P1 is thrown away from P2 in a short arc (~0.4 m high, ~0.6 m back, 23 f), bounces for ~0.1 s, lies flat on its back with the feet toward P2 and the head away, and stays down 10 s after a debug key (600 f), ~1 s after a real Absolute (60 f), then rises (16 f) to standing. P2 does not move.
2. [ ] Press `2`: same, but P1 lies face down with the head toward P2.
3. [ ] Hold Shift and press `2` / `3`: P2 falls, P1 stays.
4. [ ] Press `1`: both fighters back at the start, trail and transition log cleared.
5. [ ] Land the real Absolute (`d/b+3`, 40 f startup) on P2 standing, crouching (`d`) and in the air (jump): all three launch P2 away; F1 shows `knockdown: Air_Hit -> FUFT`.
6. [ ] While P2 lies: your `1` and `2` whiff over it (F1: green volume is only 0.3 m tall), your `d/b+4` and `d/b+3` hit it but nothing happens to it (no second launch).
7. [ ] While P2 lies, mash every key on P2: nothing responds until the rise ends.
8. [ ] Walk into the lying fighter: you stop at 0.9 m, nobody jumps or teleports; dash into it: same.
9. [ ] Blocking (`b`, `d/b`) does not stop the Absolute; a sidestep or backdash right after you press `d/b+3` makes it whiff (no launch).

### 8c. Hand moves and strings (play-test, `make run`; NOT verified by the agent, no window was available)

Buttons: P1 `U` = 1, `I` = 2 (see main.odin); the direction is read on the frame of the button press. F1 shows the volumes and the stats line (`atk=` is the move row id, 1..32).

1. [ ] `1` and `2` alone: two quick high punches (left, right). Against `b` held: BLOCKED. Against `d` / `d/b`: WHIFF (ducked).
2. [ ] `d/f+1` (hold d + f, press 1) and `d/f+2`: slower mid punches (13 / 15 f), they HIT a crouching or d/b defender. `f+2`, `b+2`, `b+1`, `d+1`, `d/b+2` each give a different move (F1 `atk=` 11, 12, 13, 14, 15).
3. [ ] Press the button one frame BEFORE the direction (jab, then d/f): you get `1`, not `d/f+1` (the direction counts on the press frame).
4. [ ] `1` then `2` at the right moment (second press around frames 12-20 of the jab): the right punch follows at once (`atk=16`, 4 f startup); pressing `2` too early (during the first 8 frames) or very late (after the jab ended) gives a separate `2`, not the string. Same for `2,1`, `d/b+2,2`, `b+2,1`.
5. [ ] A string works whether the first punch hits, is blocked or whiffs; if the first punch gets hit by a faster move the string does not come out.
6. [ ] Hold `b` after blocking `d/b+2` (-10): the opponent's `1` (10 f) lands on you; after `d/f+2` or `b+1` (-9) you are free in time to block it.
7. [ ] Counter-hit: hit the opponent with `d/f+1` while he is in the startup of his own move: he stays stunned 2 f longer (CH +6 instead of +4).
8. [ ] `f` + `b` held together then `2`: the plain right jab (neutral), never `f+2` / `b+2`.
9. [ ] Buttons `3` and `4` are the leg moves now (8d); the old Low and Absolute are `d/b+4` and `d/b+3`.

### 8e. Hand and foot strings (play-test, `make run`; NOT verified by the agent, no window was available)

1. [ ] `1` then `3` (frames 12..22): the jab turns into a low kick (Low, blocked only by `d/b`). Same with `d` held on the `3`: `1,d+3` (slower, -3 on hit) instead.
2. [ ] `1,2,3`, `1,2,4`, `2,4`, `2,1,4`, `d/f+1,4`, `d/b+2,3`, `d/b+2,2,3`, `3,1`, `3,1,4`, and the five-hit `1,3,2,1,4`: every hit lands on a stationary defender, each level as in the table.
3. [ ] Mash `1` `1` `1`: only `1,2`-style strings fire when the follow-up is the right button; a held `3` never repeats the string.
4. [ ] Press the follow-up late on block: a gap opens (fuzzy guard), the defender can act.
5. [ ] Look at the shots `p3_*` in `build/shots/`: no pop between hits, no sliding support foot.

### 8d. Leg moves (play-test, `make run`; NOT verified by the agent, no window was available)

Buttons: P1 `J` = 3 (left kick), `K` = 4 (right kick). The direction is read on the press frame, like the hands.

1. [ ] `3` and `4` alone: a high kick (`3`, 14 f) and a roundhouse (`4`, 13 f). Against `d` / `d/b`: WHIFF (ducked). Against `b`: BLOCKED. `3` is -7, `4` is -9 on block: an `1` jab (10 f) punishes both.
2. [ ] `f+3` (sidekick, 14 f, -16 on block: very punishable), `f+4` (thrust kick, 16 f, long range 2.05 m), `b+3` (knee, 16 f), `b+4` (spinning sidekick, 17 f), `d/f+3` (12 f), `d/f+4` (20 f): F1 `atk=` 21, 22, 26, 27, 28, 29. Mids hit a crouching defender.
3. [ ] `d+3`, `d+4`, `d/b+4`: slow lows (15 / 16 / 20 f), BLOCKED only by `d/b`, they hit a standing guard. While they start (frames 4..18) the attacker's green cylinder is crouch height: the defender's `1` / `2` (High) pass over you, a `d/f+1` (Mid) still hits.
4. [ ] `d/f+3` or `d/f+4` on hit: the victim folds into a crouch for the whole hitstun (green cylinder 1.0 m), your next `1` / `2` whiffs over it, a Mid hits.
5. [ ] `4` against a defender who sidesteps right after you press: still hits (13 f is faster than any sidestep); `4` and `3` behave the same here, the tracking is verified by tests only (direct placement) and will matter for slower homing moves.
6. [ ] Strings: `d+3` then `3` at frames 18..30 (Low then Mid), `d/f+3` then `3` at 15..26 (Mid then High: on hit the second kick whiffs over the forced crouch, on block it lands), `f+3` then `3` within 4 frames (frames 16..19, the slide input; later it is a plain `3`).
7. [ ] `d/b+3` is the knockdown (graybox Absolute): 40 f startup, unblockable, launches (8b).
8. [ ] Look: the kicks reach the red volume (F1), no sliding support foot, the crouch lows keep the body low (the shin lying flat is the crouch pose, as in the idle crouch).

## 9. Decision log (needs the user's confirmation where marked)

| # | Decision | Status |
| --- | --- | --- |
| 1 | Four levels; Absolute = unblockable but evadable (user) | user decision |
| 2 | Blocking-only scope: block + hitstun + pushback; no health, damage, KO, counter-hit, launcher, juggle or chip (user, 2026-12-22) | user decision |
| 3 | Blocking is state based: only Walk_B, Guard, Crouch_Block (and Block_Stun) guard; Rising/Landing/Run/committed states and every back-turned state (ADR 0014) do not even with back held | **confirm** |
| 4 | Low has a 5 cm band: it hits the takeoff frame (y = 0) and whiffs every later airborne frame | **confirm** |
| 5 | Air hit = recorded as HIT but no reaction: jump arc continues, no pushback | **confirm** |
| 6 | Hits during stun are evaluated again (no stun immunity), so frame advantage is real | **confirm** |
| 7 | Attack facing is locked at the start (sidestep evades slow moves, fast jabs still hit a sidestep that starts after them) | **confirm** |
| 8 | Pushback applies to the defender only | **confirm** |
| 9 | `Attack` has the standing hurt volume even when started from a STAND; started from a held crouch it keeps the crouch cylinder for its first 5 frames (ADR 0031, `Fighter.resume`) | user decision |
| 10 | Whiff = move ran out without contact; an interrupted move records nothing | tool detail |
| 11 | Absolute row: 40 f startup; it now knocks down instead of a 40 f hitstun (ADR 0009, user decision 7) | user decision |
| 13 | Phase 0 (ADR 0017): counter-hit = hit during the defender's attack startup, flag in `block_stance` of Hit_Stun; `damage` / `chip_on_block` / `hitstop` are data only; buffers stay 4 / 6; stun exit through `recover_free` (held b = Guard; decided 2026-12-23, switch removed) | user decision |
| 15 | Phase 0 + 1 integration (ADR 0022): Run, Guard and Sidewalk can start attacks; the stance key of an attack command is never spent by a cancel row; no cancel out of Attack (only string links); movement taps during attack / stun recovery were not buffered until ADR 0031 (2026-12-23, user decision: buffered up to 8 f, except the crouch dash); goldens `GOLDEN_HASH_900` and `GOLDEN_COMBAT_HASH` moved with a per-frame proof | user decision + **confirm** in play |
| 14 | Phase 1 (ADR 0019): the move table is the command table (button + direction on the press-edge frame, else the neutral row); strings are link rows with a data window; a whiffed starter still links; `d/f+2` declares `Launches_On_CH` (no launch before Phase 10); numbers are archetype defaults tagged by `source` | user decision (roadmap lock-in) + **confirm** the link windows and the mid-punch rig motion |
| 16 | Phase 2 (ADR 0023): buttons 3 / 4 are the leg moves (Jin numbers by `source`); the graybox Low and Absolute rows are replaced, the Absolute lives on as `d/b+3` (row 20) so the knockdown stays testable; `Homing` re-aims the volume, `High_Crush` crouches the attacker's cylinder, `Forced_Crouch` is a `block_stance` bit in Hit_Stun; `f+3` is i14 (reference) not the roadmap's i12; goldens: `GOLDEN_COMBAT_HASH` moved with a per-frame proof | user decision (roadmap lock-in) + **confirm** the look and the numbers in play |
| 17 | Phase 3 (ADR 0024): a row has up to three follow-up branches; the held direction on the press edge decides (directed beats neutral, then `prio`, then slot); every branch is guaranteed on hit and a true blockstring at the window start, data gaps later (`branch_gap`); the pinned golden hashes did not move | built |
| 18 | Crush windows vs the squat pose (ADR 0027): every Low crushes highs for the frames its squat is visible (windows measured from the pose, `Placeholder`), the other down moves (`d+1`, `d/b+2`, `d/f+1..4`) are not crushers and show a shallow half-squat; a High cannot punish a blocked `d+3` / `d+4` / `d/b+4` | user decision (lows crush, mids stay vulnerable) + **confirm** in play that the long crushing recovery feels right |
| 12 | Knockdown loop states are lockouts: hits are recorded, no reaction, no juggle; `Air_Hit` = standing volume lifted by `y`, `Kd_Bounce` = 0.3 m, `Wake_Stand` = standing | **confirm** |

## 10. Backlog

Health / damage / KO / rounds (removed from this pass by the user, may return later), hitstop, counter-hit launch effects (the flag exists, ADR 0017), launchers, juggle / air stun, throws, chip damage, crush states (highCrush / lowCrush moves, see [moveset.md](moveset.md)), wall splat / carry, per-character JSON moves (ADR 0002), crouch attacks with a lowered hurt volume, attack cancels, hitstop, side switching.
