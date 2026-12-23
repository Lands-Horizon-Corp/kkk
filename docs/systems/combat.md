# System: combat (hit levels, blocking, stun, pushback)

- **Package:** `src/sim/combat.odin` (attack table, volumes, hit resolution), `src/sim/states_combat.odin` (Attack / Hit_Stun / Block_Stun state handlers, ADR 0007), hooks in `src/sim/sim.odin` (`step`, `sanitize`) and `src/sim/push.odin` (`realign_facing`), tests in `tests/sim/sim_suite_block_test.odin` (see [tests.md](tests.md)); render in `src/render/render.odin`.
- **Status:** blocking-only pass built and tested (graybox attacks on buttons 1..4). There is **no health, damage or KO** (removed by user decision, 2026-12-22, see the ADR 0006 amendment): the visible outcome of an attack is HIT (hitstun + pushback), BLOCKED (blockstun + pushback) or WHIFF. Model decision: [ADR 0006](../decisions/0006-hit-hurt-and-blocking-model.md). Movement rules: [movement.md](movement.md).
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

## 2. Attack table (graybox placeholders, all tunable)

`src/sim/combat.odin:79` (`ATTACKS`, rows are `Move_Def`). Frame numbers are Tekken-style: the step the button is pressed is frame 1, the first active frame is frame `startup`. Total lockout = startup + active + recovery. Advantage = `startup + stun - total - 1` (verified by `test_integ_atk_frame_advantage_measured` from real steps).

| Btn | Move | Level | Start | Active | Recov | Total | Blockstun | Hitstun | On block | On hit | Pushback | Reach | Radius | Max range |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | High jab | High | 10 | 3 | 12 | 25 | 17 | 24 | +1 | +8 | 0.15 m | 0.95 m | 0.35 m | 1.75 m |
| 2 | Mid | Mid | 14 | 3 | 16 | 33 | 14 | 24 | -6 | +4 | 0.30 m | 1.00 m | 0.40 m | 1.85 m |
| 3 | Low | Low | 18 | 3 | 20 | 41 | 12 | 26 | -12 | +2 | 0.20 m | 1.00 m | 0.35 m | 1.80 m |
| 4 | Absolute | Absolute | 40 | 4 | 28 | 72 | n/a (unblockable) | knockdown (`Air_Hit`, see grounded.md) | n/a | knockdown | knockback 0.616 m (replaces pushback) | 1.10 m | 0.45 m | 2.00 m |
| 5 | Wake low kick | Low | 14 | 3 | 22 | 39 | 12 | 24 | -14 | -2 | 0.20 m | 1.00 m | 0.40 m | 1.85 m |
| 6 | Wake mid kick | Mid | 16 | 3 | 22 | 41 | 14 | 24 | -12 | -2 | 0.30 m | 1.05 m | 0.40 m | 1.90 m |
| 7 | Toe kick | Low | 10 | 2 | 16 | 28 | 10 | 22 | -9 | +3 | 0.10 m | 0.85 m | 0.35 m | 1.65 m |
| 8 | Spring kick | Mid | 14 | 3 | 11 | 28 | 14 | 26 | -1 | +11 | 0.40 m | 1.00 m | 0.40 m | 1.85 m |

Rows 5..8 are the **wakeup attacks** (ADR 0010; **built ahead of schedule**, placeholder frame data, tunable): they have no button, they are started from the grounded states by `WAKE_RULES` (sim.md) and live in their own `Fighter_State` (`Wake_Low_Kick`, `Wake_Mid_Kick`, `Toe_Kick`, `Spring_Kick`; `atk` = 5..8 = `wake_attack_id`). Hit / block / stun / pushback / facing lock / one hit per move go through the same `resolve_combat` as the rows above. `Spring_Kick` also moves 1 m along the radial axis. Last `Attack_Row` field: `can_tech` (true for the Absolute only): the knockdown it causes can be teched in the `Kd_Bounce` window.

### 2a. `Move_Def` (Phase 0 data layer, ADR 0017)

`Attack_Row` is now an alias of `Move_Def` (same numbers, rows written with named fields). Fields: `id` (1..8), `name`, `level` (the roadmap's `hit_level`), `damage`, `chip_on_block`, `hitstop` (**data only, always 0, never applied: the game stays health-free and has no hitstop**), `startup`, `active`, `recovery`, `blockstun`, `hitstun`, `ch_hitstun` (0 = same as `hitstun`), `cancel_from_frame` (0 = none; not wired), `pushback`, `reach`, `radius`, `knockdown`, `orient`, `can_tech`, `flags` (`Move_Flags`: `Homing`, `High_Crush`, `Low_Crush`, `Armor`; declared, nothing reads them yet). Not in the struct yet: `left_track_frames`, `right_track_frames` and the `cs` / `js` / `pc` / `parry` windows (Phases 2, 8). The buffers stay `ATTACK_BUFFER_FRAMES` 4 and `CANCEL_BUFFER_FRAMES` 6 with the 16-frame ring (user decision; the roadmap asks 8 f, see roadmap.md decisions).

**Frame advantage** is a pure function of the data: `frame_advantage(move, kind, counter := false)` = `(stun - 1) - (active + recovery)`, `stun` = `blockstun` for `.Blocked`, `hit_stun_length(move, counter)` for `.Hit`; the hit frame is frame 1 of the stun, so the same number as `startup + stun - total - 1`. It is checked against the real sim (first step the attacker is free minus the first step the defender is free) by `test_p0_sync_frame_advantage_matches_the_real_sim` and printed, with the measured value, in section 10.6 of movement.md (`make framedata`, 0 FAIL).

**Counter-hit:** a hit (not a block) that lands while the defender is inside the STARTUP of its own attack (`state_frame + 1 < startup` of its live row, wake attacks included) is a counter-hit. It is decided in the first pass of `resolve_combat` from the same snapshot as everything else, so a same-frame trade (both first active frames on one step) is NOT a counter-hit and stays symmetric. The mark is stored in `Fighter.block_stance` of the defender's `Hit_Stun` (`STANCE_COUNTER_HIT` = 2; `block_stance` was Block_Stun only, so no new field, no layout change, `is_counter_hit(f)` reads it) and ends with the stun. Effect: `hit_stun_length(row, true)` = `ch_hitstun` when it is set, else `hitstun`. Every row has `ch_hitstun` 0 today, so a counter-hit only sets the flag (HUD / tests / later launch effects).

**One hit per move:** `has_hit` is set on the first connect and the resolver skips an attacker with `has_hit = 1`, so the 3 or 4 active frames never hit twice (`test_p0_happy_multi_frame_active_window_hits_once`).

**Stun exit (ADR 0017, user decision 2026-12-23):** `stun_update` ends through the shared `recover_free` helper: b -> `Guard` (8 f lockout, it was `Walk_B`), d/b -> `Crouch_Block`, d -> `Crouch`, f -> `Walk_F`, nothing -> Neutral, all on the exit step itself (zero dead frames, `make transitions` shows no flag). The old `STUN_RECOVER_FREE` switch is removed.

Two more columns of `Attack_Row`: `knockdown` (bool; only the Absolute) and `orient` (grounded state the victim ends in, relative to the attacker; Absolute = `FUFT`). The row's `hitstun` / `pushback` are unused while `knockdown` is set.

Max range = reach + radius + 0.45 (hurt radius), centre to centre. Spawn gap is 4 m, so nothing connects until someone walks in (walk speed 0.045 m/f).

Buttons: sim `Button.B1..B4` = 1..4. P1 `U I J K`, P2 numpad `7 8 4 5` (`src/main.odin:40-47`; the key latch keeps one-frame taps). Attack inputs are press edges only (a held button fires once), never directions, and never count towards a double-tap.

**Starting an attack:** from Neutral, Walk_F, Walk_B, Crouch, Crouch_Block (and Sidewalk/Run-stop frames that fall back to Neutral). A press up to `ATTACK_BUFFER_FRAMES` (4) frames before the fighter becomes free (end of Rising, Guard, Attack, stun) still starts the move on the first free step; older presses are lost. Ignored in Sidestep, Sidewalk (held), Dash_F, Run, Backdash, Pre_Jump, Jump, Rising/Guard/stun (until free). If two buttons are buffered the newest press wins, ties go to the lower button. Starting an attack consumes the cancel buffer (`consume_inputs`). Attacks do not cancel into anything in this pass.

### 2b. Invulnerability and volumes of the wake states (ADR 0010, decisions 5 and 6 of grounded.md)

By geometry wherever possible: `is_low_body` states (rolls incl. the diagonals Roll_FL / Roll_FR, tech rolls, `Quick_Back_Roll`, `Wake_Backdash` for `state_frame` < 10, `Spring_Kick` < 8, wake low / mid / toe kick while `state_frame + 1 < startup`) use the grounded 0.3 m hurt volume, so High and Mid pass over and Low / Absolute still hit. The only explicit flag is `is_invulnerable`: tech rolls hit nothing for `state_frame < TECH_INVULN_FRAMES` (8, tunable) against every level, including Low and Absolute. After the low phase the wake attacker has the standing volume again.

## 3. Geometry

- **Hit volume** (only during the active frames): vertical cylinder, centre = attacker `pos + face * reach` (face is locked at the start of the move), radius `radius`, height band by level (`combat.odin:13-20`): High 1.20-1.70 m, Mid 0.60-1.30 m, Low 0-0.05 m, Absolute 0-1.70 m.
- **Hurt volume**: cylinder at the defender's `pos`, radius `PUSHBOX_RADIUS` 0.45, from `y` to `y + 1.80` (standing, airborne, `Air_Hit`, `Wake_Stand`), `y + 1.00` (Crouch, Crouch_Block, crouch Block_Stun) or `y + 0.30` (`HURT_GROUND_H`: `Kd_Bounce` and the four grounded states; High and Mid bands start at 1.20 / 0.60 so they whiff by geometry, Low and Absolute reach it).
- **Hit** = vertical bands overlap AND horizontal distance between the centres <= `radius + 0.45` (integer compare of squared raw values, no sqrt).
- Consequences: High (1.20+) whiffs over a crouch (top 1.00); Mid (0.60-1.30) hits a crouch; Low (<= 0.05) whiffs once the feet are above 5 cm (any airborne frame after the takeoff frame); lateral offset beyond `radius + 0.45` (0.80-0.90 m) whiffs.
- **Evasion measured** (tests, defender starts moving on the step the attacker presses): Sidestep (18 f arc, ~1 m) evades Low and Absolute but not the jab or Mid (they are active before the arc is wide enough, 0.5-0.7 m); Sidewalk after a sidestep evades Low and Absolute; Backdash evades all four (retreat 0.09 m/f outranges every move). Walk_B at the wall blocks; Walk_B in open space can outrange a slow move, which is why the matrix tests pin the defender to the wall.
- **Pushback**: the defender is moved `PUSH_SPEED` (0.05 m) per step along the radial axis (away from the opponent) until the row's `pushback` is used up (`push_left`). Only while in Hit_Stun / Block_Stun. The attacker is not pushed. The arena clamp applies (no wall carry or splat yet).

## 4. Data added to `Fighter` (all 4 bytes)

`atk` (1..4 while in Attack else 0), `has_hit` (1 = this move already connected), `stun_len` (frames of the current stun, entry step included), `block_stance` (0 stand / 1 crouch in Block_Stun; 0 / `STANCE_COUNTER_HIT` 2 in Hit_Stun), `push_left` (Fixed), `out_kind` (`Hit_Kind` of this fighter's last attack: 1 hit, 2 blocked, 3 whiff), `out_level`, `out_frame` (`hist_n` when recorded; render flash age). Knockdown adds `kd_orient` and `kd_stay` (see [grounded.md](grounded.md)). `Fighter` = 164 B, `Game_State` = 336 B (see [sim.md](sim.md)). Public API: `ATTACKS`, `Move_Def`, `Move_Flags`, `frame_advantage`, `hit_stun_length`, `is_counter_hit`, `attack_row`, `attack_button`, `attack_total`, `attack_active`, `attack_volume`, `hurt_volume`, `guard_kind`, `guard_blocks`, `Hit_Level`, `Hit_Kind`.

## 5. Resolution order (inside `step`)

update fighters (states, attack start, stun expiry) -> displacement (+ pushback) -> pushbox / arena -> **`resolve_combat`** -> `realign_facing`. `resolve_combat` first decides both directions from the same snapshot (`hit_connects` + `guard_kind`), then applies attacker bookkeeping (`has_hit`, `out_*`) for both, then defender reactions for both (stun, pushback). Therefore trades hit both fighters, a defender interrupted mid-attack loses the move, and swapping the players gives the mirrored result. A move that reaches its last frame without connecting records a Whiff (`out_kind = 3`). A move interrupted by a hit records nothing.

## 6. Tests (`tests/sim/sim_suite_block_test.odin`, 42 tests)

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
| `PUSH_SPEED` | 0.05 m/f | `src/sim/combat.odin:8` | Pushback is applied faster (same distance) |
| `HURT_STAND_H` / `HURT_CROUCH_H` | 1.80 / 1.00 m | `src/sim/combat.odin:10-11` | Taller hurt volume; crouch above 1.20 would stop ducking High |
| `HURT_GROUND_H` | 0.30 m | `src/sim/combat.odin:12` | Above 0.60 Mid would hit a downed body, above 1.20 High too |
| knockdown numbers | see [grounded.md](grounded.md) 6b | `src/sim/fighter.odin:54-59` | arc height / flight, knockback, bounce, stay-down, rise |
| `BAND_*` (High 1.20-1.70, Mid 0.60-1.30, Low 0-0.05, Abs 0-1.70) | see file | `src/sim/combat.odin:14-21` | Which stance a level reaches; `BAND_LOW_HI` larger = Low hits the first airborne frames |
| `STUN_CAP` | 120 | `src/sim/combat.odin:9` | Sanitize bound only |
| `FLASH_FRAMES` | 45 | `src/render/render.odin:379` | Render: how long HIT / BLOCKED / WHIFF text stays |

## 8. Play-test checklist (blocking), run `make run`, F1 on for wireframes

Two players at the keyboard (or one controlling both). `1` jab High, `2` Mid, `3` Low, `4` Absolute. Walk into range (< 1.7 m).

1. [ ] Defender holds nothing: every button hits. Text "HIT HIGH" shows at the top, the fighter flashes white and is locked (24 / 24 / 26 / 40 f) and slides back.
2. [ ] Defender holds **back** (walk away), you press `1`: "BLOCKED HIGH", cyan tint, a small slide back.
3. [ ] Same with `2`: blocked, bigger slide.
4. [ ] Defender holds back, you press `3` (Low): it HITS.
5. [ ] Defender holds **d/b**, you press `3`: BLOCKED.
6. [ ] Defender holds d/b, you press `2`: it HITS (crouch guard does not stop Mid).
7. [ ] Defender holds d/b (or plain `d` for 8 f), you press `1`: WHIFF (the jab passes over; the red volume is above the green one in F1).
8. [ ] Defender crouches with plain `d`, you press `2` or `3`: both hit.
9. [ ] Defender jumps (`u`) and you press `3` while he is up: WHIFF; press `1` or `2`: hit.
10. [ ] Press `4`: nothing happens for ~0.7 s (40 f) then a hit (Absolute, 40 f hitstun); a defender holding back or d/b still gets hit.
11. [ ] Defender sidesteps (`u,u`) right after you press `4`: WHIFF (volume misses sideways). Same with a backdash (`b,b`).
12. [ ] Defender sidesteps right after you press `1`: the jab usually still hits (too fast); note if that feels wrong.
13. [ ] Trade: both press `1` together: both get the HIT flash and both are stunned.
14. [ ] You press `2`, defender presses `1`: the jab lands first, your Mid never comes out.
15. [ ] After a blocked/hit jab you act first: press `1` again right as you recover (buffered up to 4 f early); on hit it connects before he can move (+8).
16. [ ] Hold an attack key: only one attack, no auto-repeat.
17. [ ] Mash `1` at the opponent in Guard / Rising: the press fires the moment you become free (4 f buffer).
18. [ ] F1: green cylinders = hurt volumes (light blue while guarding), red cylinder only during active frames, stats line shows last HIT / BLOCKED / WHIFF, level.
19. [ ] Pushed against the wall: no fighter leaves the arena.

### 8b. Knockdown loop (play-test, `make run`, F1 on)

1. [ ] Press `3` (P1 = default target): P1 is thrown away from P2 in a short arc (~0.4 m high, ~0.6 m back, 23 f), bounces for ~0.1 s, lies flat on its back with the feet toward P2 and the head away, and stays down 10 s after a debug key (600 f), ~1 s after a real Absolute (60 f), then rises (16 f) to standing. P2 does not move.
2. [ ] Press `2`: same, but P1 lies face down with the head toward P2.
3. [ ] Hold Shift and press `2` / `3`: P2 falls, P1 stays.
4. [ ] Press `1`: both fighters back at the start, trail and transition log cleared.
5. [ ] Land the real Absolute (`4`, 40 f startup) on P2 standing, crouching (`d`) and in the air (jump): all three launch P2 away; F1 shows `knockdown: Air_Hit -> FUFT`.
6. [ ] While P2 lies: your `1` and `2` whiff over it (F1: green volume is only 0.3 m tall), your `3` and `4` hit it but nothing happens to it (no second launch).
7. [ ] While P2 lies, mash every key on P2: nothing responds until the rise ends.
8. [ ] Walk into the lying fighter: you stop at 0.9 m, nobody jumps or teleports; dash into it: same.
9. [ ] Blocking (`b`, `d/b`) does not stop the Absolute; a sidestep or backdash right after you press `4` makes it whiff (no launch).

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
| 9 | `Attack` has the standing hurt volume even when started from crouch | **confirm** |
| 10 | Whiff = move ran out without contact; an interrupted move records nothing | tool detail |
| 11 | Absolute row: 40 f startup; it now knocks down instead of a 40 f hitstun (ADR 0009, user decision 7) | user decision |
| 13 | Phase 0 (ADR 0017): counter-hit = hit during the defender's attack startup, flag in `block_stance` of Hit_Stun; `damage` / `chip_on_block` / `hitstop` are data only; buffers stay 4 / 6; stun exit through `recover_free` (held b = Guard; decided 2026-12-23, switch removed) | user decision |
| 12 | Knockdown loop states are lockouts: hits are recorded, no reaction, no juggle; `Air_Hit` = standing volume lifted by `y`, `Kd_Bounce` = 0.3 m, `Wake_Stand` = standing | **confirm** |

## 10. Backlog

Health / damage / KO / rounds (removed from this pass by the user, may return later), hitstop, counter-hit launch effects (the flag exists, ADR 0017), launchers, juggle / air stun, throws, chip damage, crush states (highCrush / lowCrush moves, see [moveset.md](moveset.md)), wall splat / carry, per-character JSON moves (ADR 0002), crouch attacks with a lowered hurt volume, attack cancels, hitstop, side switching.
