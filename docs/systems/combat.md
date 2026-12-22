# System: combat (hit levels, blocking, stun, pushback)

- **Package:** `src/sim/combat.odin` (attack table, volumes, hit resolution), `src/sim/states_combat.odin` (Attack / Hit_Stun / Block_Stun state handlers, ADR 0007), hooks in `src/sim/sim.odin` (`step`, `sanitize`) and `src/sim/push.odin` (`update_facing`), tests in `src/sim/sim_suite_block_test.odin`; render in `src/render/render.odin`.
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
| Airborne (Jump, `y` > 0.05 m) | HIT | HIT | WHIFF (jumped over) | HIT |
| Rising, Run, Pre_Jump, Dash_F, Attack, Hit_Stun | HIT | HIT | HIT | HIT |
| Sidestep, Sidewalk, Backdash | geometry only (section 3): evades whatever is out of reach when the move is active | | | |
| Block_Stun | keeps the stance it blocked with (standing: blocks High/Mid, crouch: blocks Low; the other levels hit) | | | |

Rules behind the table:
- **Absolute** is never blocked and ignores stance (hits crouching and jumping targets) but is an ordinary volume: a sidestep, sidewalk, backdash or range makes it whiff.
- Blocking is **state based**. `Walk_B` already means "back held and free", so nothing reads the pad during resolution. `Rising` (after a crouch) and `Run` do not guard.
- A *committed* state (Attack, Dash_F, Backdash, Sidestep ...) does not guard even with back held.
- **Interruptions:** a hit or a block interrupts every ground state (movement, Attack, Guard, Rising, Pre_Jump) into `Hit_Stun` / `Block_Stun`. Airborne: the hit is recorded (HIT flash) but there is no reaction, the jump continues (no air stun yet).
- **Stun is a lockout:** movement and attack input is ignored; only the pushback moves the fighter. A hit during `Block_Stun` or `Hit_Stun` is evaluated again (stance for blockstun, restart of hitstun), so frame advantage turns into real combos or pressure.
- **No health, damage or KO.** An unblocked hit = `Hit_Stun` + pushback, a block = `Block_Stun` + pushback, nothing else changes. Nothing can lock a fighter forever: every stun has a finite `stun_len` (<= `STUN_CAP`, sanitized) that counts down, and a re-hit only restarts it to the move's own hitstun / blockstun.

## 2. Attack table (graybox placeholders, all tunable)

`src/sim/combat.odin:51`. Frame numbers are Tekken-style: the step the button is pressed is frame 1, the first active frame is frame `startup`. Total lockout = startup + active + recovery. Advantage = `startup + stun - total - 1` (verified by `test_integ_atk_frame_advantage_measured` from real steps).

| Btn | Move | Level | Start | Active | Recov | Total | Blockstun | Hitstun | On block | On hit | Pushback | Reach | Radius | Max range |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | High jab | High | 10 | 3 | 12 | 25 | 17 | 24 | +1 | +8 | 0.15 m | 0.95 m | 0.35 m | 1.75 m |
| 2 | Mid | Mid | 14 | 3 | 16 | 33 | 14 | 24 | -6 | +4 | 0.30 m | 1.00 m | 0.40 m | 1.85 m |
| 3 | Low | Low | 18 | 3 | 20 | 41 | 12 | 26 | -12 | +2 | 0.20 m | 1.00 m | 0.35 m | 1.80 m |
| 4 | Absolute | Absolute | 40 | 4 | 28 | 72 | n/a (unblockable) | 40 | n/a | +7 | 0.50 m | 1.10 m | 0.45 m | 2.00 m |

Max range = reach + radius + 0.45 (hurt radius), centre to centre. Spawn gap is 4 m, so nothing connects until someone walks in (walk speed 0.045 m/f).

Buttons: sim `Button.B1..B4` = 1..4. P1 `U I J K`, P2 numpad `7 8 4 5` (`src/main.odin:40-47`; the key latch keeps one-frame taps). Attack inputs are press edges only (a held button fires once), never directions, and never count towards a double-tap.

**Starting an attack:** from Neutral, Walk_F, Walk_B, Crouch, Crouch_Block (and Sidewalk/Run-stop frames that fall back to Neutral). A press up to `ATTACK_BUFFER_FRAMES` (4) frames before the fighter becomes free (end of Rising, Guard, Attack, stun) still starts the move on the first free step; older presses are lost. Ignored in Sidestep, Sidewalk (held), Dash_F, Run, Backdash, Pre_Jump, Jump, Rising/Guard/stun (until free). If two buttons are buffered the newest press wins, ties go to the lower button. Starting an attack consumes the cancel buffer (`consume_inputs`). Attacks do not cancel into anything in this pass.

## 3. Geometry

- **Hit volume** (only during the active frames): vertical cylinder, centre = attacker `pos + face * reach` (face is locked at the start of the move), radius `radius`, height band by level (`combat.odin:13-20`): High 1.20-1.70 m, Mid 0.60-1.30 m, Low 0-0.05 m, Absolute 0-1.70 m.
- **Hurt volume**: cylinder at the defender's `pos`, radius `PUSHBOX_RADIUS` 0.45, from `y` to `y + 1.80` (standing, airborne) or `y + 1.00` (Crouch, Crouch_Block, crouch Block_Stun).
- **Hit** = vertical bands overlap AND horizontal distance between the centres <= `radius + 0.45` (integer compare of squared raw values, no sqrt).
- Consequences: High (1.20+) whiffs over a crouch (top 1.00); Mid (0.60-1.30) hits a crouch; Low (<= 0.05) whiffs once the feet are above 5 cm (any airborne frame after the takeoff frame); lateral offset beyond `radius + 0.45` (0.80-0.90 m) whiffs.
- **Evasion measured** (tests, defender starts moving on the step the attacker presses): Sidestep (18 f arc, ~1 m) evades Low and Absolute but not the jab or Mid (they are active before the arc is wide enough, 0.5-0.7 m); Sidewalk after a sidestep evades Low and Absolute; Backdash evades all four (retreat 0.09 m/f outranges every move). Walk_B at the wall blocks; Walk_B in open space can outrange a slow move, which is why the matrix tests pin the defender to the wall.
- **Pushback**: the defender is moved `PUSH_SPEED` (0.05 m) per step along the radial axis (away from the opponent) until the row's `pushback` is used up (`push_left`). Only while in Hit_Stun / Block_Stun. The attacker is not pushed. The arena clamp applies (no wall carry or splat yet).

## 4. Data added to `Fighter` (all 4 bytes)

`atk` (1..4 while in Attack else 0), `has_hit` (1 = this move already connected), `stun_len` (frames of the current stun, entry step included), `block_stance` (0 stand / 1 crouch, Block_Stun only), `push_left` (Fixed), `out_kind` (`Hit_Kind` of this fighter's last attack: 1 hit, 2 blocked, 3 whiff), `out_level`, `out_frame` (`hist_n` when recorded; render flash age). `Fighter` = 156 B, `Game_State` = 320 B (see [sim.md](sim.md)). Public API: `ATTACKS`, `attack_row`, `attack_button`, `attack_total`, `attack_active`, `attack_volume`, `hurt_volume`, `guard_kind`, `guard_blocks`, `Hit_Level`, `Hit_Kind`.

## 5. Resolution order (inside `step`)

update fighters (states, attack start, stun expiry) -> displacement (+ pushback) -> pushbox / arena -> **`resolve_combat`** -> `update_facing`. `resolve_combat` first decides both directions from the same snapshot (`hit_connects` + `guard_kind`), then applies attacker bookkeeping (`has_hit`, `out_*`) for both, then defender reactions for both (stun, pushback). Therefore trades hit both fighters, a defender interrupted mid-attack loses the move, and swapping the players gives the mirrored result. A move that reaches its last frame without connecting records a Whiff (`out_kind = 3`). A move interrupted by a hit records nothing.

## 6. Tests (`src/sim/sim_suite_block_test.odin`, 42 tests)

`make test-cat CAT=block` = the 19 `test_block_*` tests; `make test-cat CAT=atk` = all 42 combat tests across categories.

| Category | New | What |
| --- | --- | --- |
| block | 19 | full 4 levels x 10 stances matrix (Standing, Standing_Back, Crouch, Crouch_Block, Airborne, Guard, Rising, Run, Sidestep, Backdash) incl. hit / blocked / whiff checks; role-swap symmetry of the whole matrix; Absolute never blocked; High ducked; Low-vs-airborne boundary (`y` = 0, 5 cm, +1 raw, 0.5 m); crouch pending still standing; whiff by range (+-1 cm of max range, all 4); whiff by sidestep / sidewalk / backdash; facing locked during Attack; contact step = startup; hitstun frame counts per move; blockstun frame counts + no chip + stance; stun is a lockout; pushback exact and radial (hit and block); pushback at the wall; one hit per move (ground and air); simultaneous trade symmetric; hit interrupts the slower move; stance kept during blockstun |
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

## 7. Tunable constants

| Constant | Now | File:line | If you raise it |
| --- | --- | --- | --- |
| `ATTACKS` rows | table above | `src/sim/combat.odin:51` | per move: startup/active/recovery, stun, pushback, reach, radius |
| `ATTACK_BUFFER_FRAMES` | 4 | `src/sim/combat.odin:7` | Attack presses are remembered longer through lockouts |
| `PUSH_SPEED` | 0.05 m/f | `src/sim/combat.odin:8` | Pushback is applied faster (same distance) |
| `HURT_STAND_H` / `HURT_CROUCH_H` | 1.80 / 1.00 m | `src/sim/combat.odin:10-11` | Taller hurt volume; crouch above 1.20 would stop ducking High |
| `BAND_*` (High 1.20-1.70, Mid 0.60-1.30, Low 0-0.05, Abs 0-1.70) | see file | `src/sim/combat.odin:13-20` | Which stance a level reaches; `BAND_LOW_HI` larger = Low hits the first airborne frames |
| `STUN_CAP` | 120 | `src/sim/combat.odin:9` | Sanitize bound only |
| `FLASH_FRAMES` | 45 | `src/render/render.odin:230` | Render: how long HIT / BLOCKED / WHIFF text stays |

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

## 9. Decision log (needs the user's confirmation where marked)

| # | Decision | Status |
| --- | --- | --- |
| 1 | Four levels; Absolute = unblockable but evadable (user) | user decision |
| 2 | Blocking-only scope: block + hitstun + pushback; no health, damage, KO, counter-hit, launcher, juggle or chip (user, 2026-12-22) | user decision |
| 3 | Blocking is state based: only Walk_B, Guard, Crouch_Block (and Block_Stun) guard; Rising/Run/committed states do not even with back held | **confirm** |
| 4 | Low has a 5 cm band: it hits the takeoff frame (y = 0) and whiffs every later airborne frame | **confirm** |
| 5 | Air hit = recorded as HIT but no reaction: jump arc continues, no pushback | **confirm** |
| 6 | Hits during stun are evaluated again (no stun immunity), so frame advantage is real | **confirm** |
| 7 | Attack facing is locked at the start (sidestep evades slow moves, fast jabs still hit a sidestep that starts after them) | **confirm** |
| 8 | Pushback applies to the defender only | **confirm** |
| 9 | `Attack` has the standing hurt volume even when started from crouch | **confirm** |
| 10 | Whiff = move ran out without contact; an interrupted move records nothing | tool detail |
| 11 | Absolute row: 40 f startup, 40 f hitstun (very slow, long stun) | tunable |

## 10. Backlog

Health / damage / KO / rounds (removed from this pass by the user, may return later), counter-hit, launchers, juggle / air stun, throws, chip damage, crush states (highCrush / lowCrush moves, see [moveset.md](moveset.md)), wall splat / carry, per-character JSON moves (ADR 0002), crouch attacks with a lowered hurt volume, attack cancels, hitstop, side switching.
