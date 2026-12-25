# Roadmap: attacks, combat and match loop (Phases 0-13)

- **Status:** plan only, saved from the user's master checklist (2026-12-23). Nothing here is built except what the "Built" column says. All frame numbers below come from the user's checklist (Tekken 7 / 8 style) and are **tuning placeholders**; our own numbers live in [moveset.md](systems/moveset.md) and the sim.
- **Visual gate (user, 2026-12-23):** before a phase is called done and the next one starts, the phase's moves are also LOOKED AT with the headless screenshot tool (`tools/shots`, [shots.md](systems/shots.md) once built) in addition to the tests; the findings and the image paths go into the phase report. It draws the same pose data as the game, not the real renderer, so the user still checks colours, lighting and camera.
- **Rule:** movement is finished and play-tested by the user; Phase 2 work starts only when the user says go. Every phase ends with a verification gate (tests in the six categories happy / sad / poison / zero / sync / chaos, `make framedata`, `make transitions`, golden hashes proven per frame).

## Where we are

| Phase | Topic | Built today |
| --- | --- | --- |
| 0 | Attack pipeline: frame model, input latch and buffer, `Move_Def`, hit/hurt volumes, single-hit, hit level vs defence, counter-hit | Partly: 4 graybox attacks (`ATTACKS`), startup/active/recovery, hit and hurt volumes, one hit per move, High/Mid/Low/Absolute vs Guard / Crouch_Block / Bt, stun and pushback, 16-frame input ring, 4 f attack buffer, 6 f cancel buffer. **Built 2026-12-23 (ADR 0017):** `Move_Def` data layer (all roadmap fields except tracking frames and the `cs` / `js` / `pc` / `parry` windows; `damage`, `chip_on_block`, `hitstop` are data only), `frame_advantage` from the data (verified against the sim, printed by `make framedata`), counter-hit flag when hit during attack startup with `ch_hitstun` support (all rows 0), multi-frame active dedup test, full hit-level matrix test, notation-script test helper, category `p0` (35 tests). Not built: hitstop, the 8 f buffers (we keep 4 / 6, user decision), nothing else of Phase 0. **Stun exits done (2026-12-23):** hitstun and blockstun end through `recover_free` (held `b` = Guard, 0 dead frames; `GOLDEN_HASH_900` re-proved). **Integrated with movement 2026-12-23 (ADR 0022).** Phase 0 is finished apart from hitstop and the 8 f buffers (user decisions) |
| 1 | Hand moves (`1`, `2`, directional and WS hands, hand strings) | **Built 2026-12-23 (ADR 0019), apart from the WS hands:** the move table is the command table (button + direction on the press-edge frame, else the neutral move; `u` counts as neutral), the nine singles `1`, `2`, `d/f+1`, `d/f+2`, `f+2`, `b+2`, `b+1`, `d+1`, `d/b+2` (High / Mid only, `source` tag per row) and the four string links `1,2`, `2,1`, `d/b+2,2`, `b+2,1` (own startup / level / advantage, data windows, a whiffed starter still links), `d/f+2` declares `Launches_On_CH`, the i10 punish floor is proved with scripts (-10 `d/b+2` punished, -9 `d/f+2` / `b+1` safe), category `p1` (34 tests), `make framedata` rows 9..19 (0 FAIL). Deferred: **`WS+1` / `WS+2` to Phase 6** (hands out of the crouch rise), the **`d/f+2` counter-hit launch to Phase 10** (flag + `ch_hitstun` only), string branches / delays to Phase 3, chord `1+2` to Phase 4. Buttons 3 and 4 are untouched (Phase 2). **Integrated with the movement set (ADR 0022): Run / Guard / Sidewalk attack, stance keys kept for the command, 16 screenshot sequences** |
| 2 | Leg moves (`3`, `4`, lows, crush flags, homing, leg strings) | **Built 2026-12-23 (ADR 0023), apart from WS+4 (Phase 6):** rows 3 / 4 real, ids 20..32, homing and high-crush data, forced crouch, strings `d+3,3` `d/f+3,3` `f+3~3`; `f+3` is i14, CH launch / crumple are flags only |
| 3 | Hand + foot strings, branch priority | **Built 2026-12-23 (ADR 0024):** rows 33..47 (15 strings incl. the stress chains), up to 3 branches per row (specificity, `prio`, slot), `branch_gap` fuzzy-guard / delay data, category `p3` (25 tests), `make framedata` 0 FAIL, `make transitions` clean, golden hashes unchanged. Deviations: `1,2,3` / `1,2,4` / `d/b+2,2,3` hit numbers are placeholders (reference hits launch, Phase 10), `d/b+2,3` +7a airborne not modelled |
| 4 | Chords (`1+2`, `3+4`, chord window 1-2 f) | **Built 2026-12-23 (ADR 0028):** `CHORD_WINDOW_FRAMES` 2, rows 48..53 (`1+2`, `f+1+2`, `d/f+1+2` Placeholder, `b+1+2`, `3+4` Placeholder, `d+3+4` launcher with a High_Crush window), chord replaces the single in startup without a dead frame, chord wins over a string link, reserved pairs `1+3` `2+4` `1+4` `2+3` and stance chords inert, category `p4` (25 tests), `GOLDEN_COMBAT_HASH` moved with per-frame proof. Deferred: `d/b+1+2` Power Stance (Phase 7), the `b+1+2` sabaki window (Phase 8), the launches (Phase 10, flag only), second hit of `f+1+2` / `d+3+4` |
| 5 | Attack verification gate (framedata tool, trans audit, tests) | **Built 2026-12-24 (ADR 0033), no sim change, goldens unchanged:** `make gate` (check, test, framedata, transitions, latency, smooth, realloop, lint, smoke, `FUZZ=1` adds fuzz), [framedata.md](systems/framedata.md) for every row 1..53 with the Jin comparison (4 deviations, all explained in `deviations.json`, validator tested) and the punish-floor audit (worse than -14: rows 21 and 53, the Phase 6 baseline), [input-latency.md](systems/input-latency.md) per state pinned to the whole `Fighter_State` enum, category `p5` (18 tests): latency, chord spacing, dedup, mirror, CH, punish floors played by the sim, rollback at every window edge, same-frame trades for every pair. **Found:** the high-crush windows of rows 23 / 24 / 25 / 53 cover their whole recovery, so the i10 jab never punishes them (the i15 mid does). **Not covered:** hitstop (not built, the rollback-inside-hitstop test is pending and turns red when it is built; option B, a pass before Phase 8, recommended), the 48-tick ring (Phase 6), symmetric Homing (Phase 8), link rows in the trade test |
| 6 | Movement-to-attack hybrids (FC / WS attacks, crouch dash, dash, run, sidestep, jump, back-turned kit) | **Slice 6a built 2026-12-25 (ADR 0034):** 48-tick ring, `Unbufferable`, `WS+1` / `WS+2` / `WS+4`, `FC.d/f+4` (rows 54..57), category `p6a`. Open: 6b crouch dash + just frames, 6c dash / run / sidestep, 6d jump, 6e back-turned kit. Movement itself is built (ADR 0012-0015). **Pushback feel pass (ADR 0035, 2026-12-25):** eased slide, block pushback shared with the attacker, wall remainder, category `pb` (19 tests), goldens regenerated with a per-tick proof, switch `PUSHBACK_FEEL` |
| 7 | Stances and cancel graphs | No |
| 8 | Defence: crush, power crush, rage armor, parries, homing, reversal break | No (geometry crush exists for grounded hurt volume only) |
| 9 | Throws, throw breaks, side switching | No |
| 10 | Juggles, scaling, knockdown, okizeme | Knockdown, grounded poses, wake-up and rolls built (ADR 0009, 0010, 0012); juggles and scaling not |
| 11 | Walls and stage hazards | Arena clamp and wall slide only |
| 12 | Match loop, health, rounds, timer | No. Health, damage and KO were removed on purpose |
| 13 | Rage, Heat, Ki charge (`Ruleset_Config`) | No |

## Decisions (1-6 locked in 2026-12-23, 7 still open)

1. **Health and damage.** (Phase 0 default chosen by the user: stay health-free; `damage` and `chip_on_block` exist in `Move_Def` as data only.) Phase 0, 10, 12 and 13 assume HP, damage, chip and KO. On 2026-12-22 the user chose "just blocking, no health" and it was removed (ADR 0006 amendment). Confirm that health returns at Phase 12, or keep the game health-free.
2. **Hit levels.** (Phase 0 default: keep High / Mid / Low / Absolute, no `sl` / `throw` yet.) The checklist uses `h m l sl unblockable throw`. We have `High / Mid / Low / Absolute` (Absolute = unblockable, still evadable). Decide whether to add `sl` (special low) and `throw` as new levels.
3. **Buffers.** The checklist says 8 f recovery buffer and 6 f round-start buffer. We have `ATTACK_BUFFER_FRAMES` 4, `CANCEL_BUFFER_FRAMES` 6 and 16-frame input history. **User decision (2026-12-23): keep 4 / 6 / 16, do not change them in Phase 0.** A 48-tick ring is asked for in Phase 6 (ours is 16).
4. **Movement numbers.** Checklist: sidestep linger 42 f, crouch dash `f,n,d,df`, full crouch 11 f. Ours: sidestep 18 f / 1.0 m, crouch dash 14 f, full crouch 11 f (matches). Confirm 42 f means a cancellable linger, not the move length.
5. **Character data.** Examples are Jin's. Our roster is the Filipino historical set, so each move number is an archetype default to retune per fighter ([moveset.md](systems/moveset.md)).
6. **Just frames.** Phase 6 needs an exact-tick matcher (`df#2`). Ours matches taps inside windows only. This is a new input rule and needs an ADR.

### Lock-in (user, 2026-12-23)

| # | Decision | Effect on the phases |
| --- | --- | --- |
| 1 | Health and damage: the game stays health-free (ADR 0006 amendment). `damage` and `chip_on_block` stay inert fields on `Move_Def`. HP and KO come back only when the user flips the Phase 12 gate. | Phases 0-5 stay on frame data, blocking and hit reactions; no KO or round-end logic early. |
| 2 | Hit levels: keep High / Mid / Low / Absolute in Phase 0. Add `Special_Low` (`sl`) when building `BT.d+1` / `BT.d+2` (Phase 6) and `Throw` (`t`) in Phase 9. | No churn in the Guard / Crouch_Block / Bt_* defence tables before throws and back-turned generics exist. |
| 3 | Buffers: keep 4 / 6 / 16 as decided. Add a separate `history_ring_48` (or widen the directional ring) only in Phase 6 for crouch dash, run and long holds. The 8 f / 6 f numbers in the spec are tuning targets, not Phase 0 rewrites. | Golden hashes stay stable during early attack wiring; clean hook for Phase 6 motion parsing. |
| 4 | Movement numbers: 42 f is a cancellable linger, not an uninterruptible 42 f lock. Keep the 18 f / 1.0 m sidestep and the 14 f crouch dash baseline; reconcile the linger timer in the Phase 6 transitions pass. | Matches ADR 0012-0015 behaviour without silently changing frame data. |
| 5 | Character data: the Jin numbers are archetype defaults only. Tag entries with archetype and source metadata (`patch_version`, `verified_source`) and retune per Filipino fighter in [moveset.md](systems/moveset.md). | Balance assumptions do not leak into per-character invariants. |
| 6 | Just frames: gate `df#2` behind a new ADR before Phase 6. Keep window-based tap matching in Phases 0-5; add exact-tick edge detection (direction edge and button edge on the same tick) as an opt-in move flag. | No exact-tick rule enters the sim before its ADR. |

| 7 | Opposing directions: `f+b` and `u+d` held together resolve to Neutral on the latched input, applied BEFORE the 16-frame ring (and later the 48-tick ring), so a dirty chord never leaves a phantom `f` or `b` edge. Stateless (no last-wins / first-wins timestamps), mirrors across P1 / P2. SOCD stays on the directional axes only: the button chords `1+2`, `3+4`, `1+3`, `2+4` are untouched. It is a deliberate behaviour change, so it needs an ADR and a golden-hash differential proof that only ticks where `f+b` or `u+d` are held diverge. | **Built 2026-12-23 (ADR 0018).** Own pass after the Phase 0 stun-exit pass, golden diff isolated: `GOLDEN_HASH_900` / `GOLDEN_KBD_HASH` unchanged, `GOLDEN_COMBAT_HASH` moved and proved to first differ at an opposite-cardinal tick. Recordings store the canonical pad (`kkk-rec 2`, v1 rejected); supersedes the raw-pad rule of ADR 0016. The 48-tick ring (Phase 6) must be fed from the same canonical pad. |

## Phases (checklist, condensed)

### Phase 0: core attack pipeline

- Fixed 60 Hz, `Startup` / `Active` / `Recovery`; frame advantage = defender stun remaining minus attacker recovery remaining.
- Input latch and buffer: 8 f recovery buffer (9 f link window), 6 f round-start buffer (7 f), attack buffering beats movement buffering, minimum 2 f latch delay.
- `Move_Def`: `id`, `hit_level`, `damage`, `chip_on_block`, `startup`, `active`, `recovery`, `hitstop`, `blockstun`, `hitstun`, `ch_hitstun`, `cancel_from_frame`, `left_track_frames`, `right_track_frames`, `cs` / `js` / `pc` / `parry` windows, `flags`.
- Hit and hurt volumes stay separate from the 0.90 m pushbox; one hit per attack instance (`has_hit`).
- Defence wiring: Guard blocks `h` / `m` and eats `l`; Crouch_Block blocks `l`, ducks `h`, eats `m`; Bt_Neutral / Bt_Crouch eat every blockable level.
- Counter-hit flag when hit during attack startup. Hitstun and blockstun exit through `recover_free` (0 dead frames).

### Phase 1: hands (`1` left punch, `2` right punch)

- Goal: `i10` punish floor (-10 punishable, -9 safe), high ducking, mid checks, hand strings.
- Singles: `1` (i10 h, +1 on block), `2` (i10 h, 0), `d/f+1` (i13 m), `d/f+2` (i15 m, CH launch), `f+2`, `b+2`, `d+1`, `d/b+2`, `WS+1`, `WS+2` (i14 launcher). **Built (ADR 0019): everything except `WS+1` / `WS+2` (Phase 6) and the CH launch (Phase 10); numbers in [combat.md](systems/combat.md) section 2.**
- Strings: `1,2` (h,h), `2,1` (h,m), `d/b+2,2` (m,h), `b+2,1` (m,m).

### Phase 2: legs (`3` left kick, `4` right kick)

- Goal: lows, crush flags (`cs` / `js`), homing and tracking, range kicks.
- Singles: `3` (i14 h), `4` (i13 h homing, the first sidestep / sidewalk tracking test), `f+3` (i12 m), `f+4`, `d+3` / `d+4` (l, high crush), `d/b+4` (l), `b+3` / `b+4` (m, CH crumple), `d/f+3` / `d/f+4` (m, forced crouch on hit), `WS+4`.
- Strings: `d+3,3` (l,m), `d/f+3,3` (m,h), `f+3~3` (slide-input timing).

### Phase 3: hand + foot strings

**BUILT 2026-12-23 ([ADR 0024](decisions/0024-hand-foot-strings.md)).**

- Goal: mixed levels, branch priority, delay and fuzzy-guard windows.
- Hand to foot: `1,3`, `1,d+3`, `1,2,3`, `1,2,4`, `2,4`, `2,1,4`, `d/f+1,4`, `d/b+2,3`, `d/b+2,2,3`. Foot to hand: `3,1`, `3,1,4`. Stress: `1,3,2,1` and `1,3,2,1,4`.
- Check that `1,d+3` vs `1,3` resolves cleanly and buffered inputs never fire twice.

### Phase 4: chords

- `CHORD_WINDOW_FRAMES` 1-2 f: `1` on frame N and `2` on N+1 resolves to `1+2` (cancels the frame-0 startup of `1`).
- **Built (ADR 0028).** Hand chords: `1+2`, `f+1+2`, `d/f+1+2`, `d/b+1+2` (Power Stance, deferred to Phase 7, inert now). Leg chords: `3+4`, `d+3+4` (i15 launcher, low crush). `1+3` / `2+4` reserved for throws (Phase 9); `1+4` / `2+3` for Heat Burst (Phase 13). Chords override single-limb normals inside strings and cancels.

### Phase 5: core attack verification gate

- **Input-spacing rule to document in the gate tests (Phase 4 decision):** two presses 1 or 2 frames apart form a chord (`CHORD_WINDOW_FRAMES` = 2); string links meant as two presses need at least 3 frames between them. The 1-2 tick Attack flash of a single before a reserved chord partner arrives stays (delaying singles would break the i10 baseline), but the sim cancel is now clean (ADR 0031: exact prior state, no whiff, no dead frame).

- **Cross-phase gate row (ADR 0026, 2026-12-23): done for Phases 1 to 3.** The combination fuzz now has all 60 families (movement, hands, legs, the 15 strings); category `xphase` proves every command from every movement state, 60 seeds of random mixed chains, determinism / mirror / rollback, the hit-level matrix of every row, the frame-advantage table and hand > string > kick crossings; 7 `seq_xphase_*` sheets. The open item "crouched-looking moves without crush data" is closed by ADR 0027 (lows crush for the frames their squat shows, the other down moves are shallow and stay hittable); Phase 6 still owns real crouch-stance hurtboxes and the stance memory the sim lacks.

- `tools/framedata` emits startup, active, block, hit, CH and crush frames. `trans` audit across Attack to Neutral / Guard / Crouch / Back-turned. **Covered 2026-12-23 (ADR 0022): `make transitions` attack audit (attack-in, attack-out, stun-out, string links; Back-turned has no normals until Phase 6), 15 `trans2` tests, combination fuzz.**
- Tests: 1 f chord forgiveness, multi-frame active dedup, same-frame trade, rollback inside hitstop / hitstun / string cancel, P1 / P2 mirror hash. **Covered (ADR 0022): rollback inside hitstun / blockstun / string link, P1 / P2 mirror, same-frame trade (p0). Phase 4 adds 1 f / 2 f chord forgiveness, chord in a link window, rollback inside the chord window and move (p4). Not covered: hitstop (not built).**

### Phase 6: movement-to-attack hybrids

- Needs a 48-tick direction history ring and an `Unbufferable` flag on motion and stance moves.
- `FC` / `WS` attacks use the `Rising` / 11 f full-crouch window (already built); `FC` `db` / `df` + button right after ducking a high.
- Crouch dash and just frames: no `CD` buffering during recovery or blockstun; up to 10 f of `d` hold with crouched hurtbox; exact-tick `#` matcher (`df#2`): standard `i14`, perfect `f,n,df#2` `i13`; mixups `DF+4,2`, `CD.f,f+3`, `CD.f,f+2`, `CD.f+4`, `CD.throw`.
- Dash and run: tiers `f,F` dash, normal run (about 2.40 m), long run (3+ steps, 32 f+) with shoulder, stomp, slide, dive; the third `f` always gives at least 1 frame of run state even at point blank.
- Sidestep and sidewalk: 42 f linger, cancel to guard or `SS.button`, `d,n` foreground sidestep from FC, buffered sidewalk.
- Jumping: Airborne and Low Crush stay separate flags (low crush implies airborne, not the reverse); `ub` then `b` cancels jump startup into standing guard.
- Back-turned kit: no guard, normals or hop; `BT.1` / `BT.2` (i8), `BT.3` / `BT.4` (i10), `BT.d+1` / `BT.d+2` (i10 sl), `BT.d+3` / `BT.d+4` (i12 l), `BT.uf+1` (i18 m), `BT.uf+2` (i44-46 m), `BT.uf+3` / `BT.uf+4` (i17 m), `BT.1+3` / `BT.2+4` (i12-14, 35 dmg).

### Phase 7: stances and cancel graphs

- `Stance_ID` enum and a per-stance `Sub_Move_Table` (unbufferable before entry).
- Displacement entries (forward vs backward stance entry), hold-button attack transitions (`2,4,F`, `f+4,F`, `b,f+2,3,F`, `b+3,F`), branch-conditional overrides (entering from a move can change startup and hitbox), multi-stage stance cancel back to standing guard.

### Phase 8: defence, armor, crush, parry and homing

- Active-frame evaluation order: `Intangible`, `Crush`, `Parry` / `Reversal` / `Sabaki`, `Power Crush` / `Rage Armor`, `Block`, `Hit`.
- High crush and low crush only (no mid crush).
- Power crush: absorbs `h` / `m`, armor from frame 7 (T8) or 8 (T7), damage taken is recoverable HP, loses to lows, throws, unblockables and reversal break.
- Rage armor: from frame 8, absorbs everything, 25% damage reduction, no CH before armor frames.
- Parries and reversals: evading parry (deflects `h` / `m`), sabaki, attack reversal (recoverable HP in T8), universal low parry (`df` tap on a low).
- **Open item from Phase 4 (user decision 2026-12-23):** make homing tracking explicitly symmetric for mirrored play (button `4` tracks the attacker's left only today, so the x-mirror test in `trans2` stops comparing at the first live Homing frame at a lateral offset). Keep the sim as is until this phase; the relaxed mirror test stays until then.
- Homing: `is_homing` bool plus per-move `left_track_frames` / `right_track_frames`. Reversal break bypasses parry, sabaki, reversal and power crush, not rage art armor.

### Phase 9: throws, breaks, side switching

- Needs two-actor choreography state, a break window before damage commits, a `break_locked` flag.
- Generic throws `1+3` / `2+4` (i12-14, 35 dmg, broken by `1` or `2`, never `1+2`); `f+1+3` / `f+2+4` are 3 f slower and homing. Command throws use the hands rule. Side, back, air, attack and low throws as listed in the checklist.
- Break rules: 20 f normal, 14 f on counter-hit, single-guess lockout, chain throws 9 f per link; unbreakable against power crush, parry and sabaki.
- Side switching swaps `facing_sign` and camera-relative inputs after the move finishes.

### Phase 10: juggles, scaling, knockdown, okizeme

- Needs `air_hit_count`, `used_tornado` (once per combo), basis-point scaling (10000 = 100%), a 2-bit grounded pose (built: 4 orientations).
- Combo: launcher, filler, tornado / screw (once, incl. wall), finisher.
- Scaling (truncate at the end): air hits 70 / 50 / 40 / 30% (launcher 100%); after wall x80% stacked; low wall slump 50 / 30%; grounded hits 80%; aerial heat burst x70%; rage x110%; stage hazard 60% then 50%.
- Wake-up matrix (built in ADR 0010 / 0012): back get-up, quickstand, side roll, front roll, wake kicks, toe kick, spring kick; auto quick back slide to add.

### Phase 11: walls and stage hazards

- Cylinder-versus-plane wall detection, `wall_hit_count`, hazard planes.
- Splat tiers high / normal / low; first splat and slump do not add to `wall_hit_count`; back-facing splat leaves a 2 f slump window before tech roll; stage breaks remove 15 recoverable HP, wall blasts and bounds 5.

### Phase 12: match loop, health, round resolution

- `Match_State`: `PRE_ROUND_INTRO`, `ROUND_START_BUFFER` (6 f), `ACTIVE_PLAY`, `HITSTOP_FREEZE`, `ROUND_END_SLOWMO`, `MATCH_OVER`.
- Constants: max HP 170 / 175 / 180, recoverable HP, 3600-tick timer (frozen during cinematics), first to 3 rounds.
- Per-tick order: 1 timestop and hitstop, 2 latch inputs, 3 locomotion and stances, 4 active frames and defence flags, 5 hitboxes, throws and trades, 6 damage, chip, stun and pushback, 7 wall and hazard crossings, 8 KO / double KO / timeout.
- Chip never takes HP below 1 (exceptions: power crush absorbed hits, heat dash combos). Same-tick `hp <= 0` is a double KO; a tied timeout replays with no score.

### Phase 13: optional comeback systems (`Ruleset_Config`)

- Rage at 20% HP or less (x110%, rage art with armor from frame 8 and 25% reduction); Heat (burst `2+3`, engager, dash, smash); Ki charge (`1+2+3+4`). All toggleable so pure fundamentals can be tested.

## Cross-cutting rules

Input priority, highest first, each latched tick:

1. Just-frame / exact-tick motion (`f,n,df#2`).
2. Stance follow-ups and string continuations (active cancel window only).
3. Throws and multi-button chords (`1+3`, `2+4`, `1+2`, `3+4`, `2+3`).
4. Motion and state-specific attacks (`iWR` / `WR`, `CD`, `f,F`, `WS`, `FC`, `SS`, `BT`).
5. Directional single normals (`d/f+1`, `b+2`, `f+4`).
6. Neutral single normals (`1`, `2`, `3`, `4`).
7. Non-attack movement.

Master determinism audit (final gate):

- 10,000-tick scripted replay run twice gives a bit-identical state hash every tick (the `src/replay` recorder already supports this, ADR 0016).
- Buffer and just-frame boundaries (8 f recovery, 6 f round start, 2 f latch, `df#2` exact tick, `CD` unbufferable).
- Transitions (`iWR` 1 f guarantee, 42 f sidestep expiry, `ub` to `b` cancel, back-turned guard lockout).
- Defence and throw locks (power crush f7 / f8, rage armor f8 + 25%, reversal break, throw break shrink 20 to 14 to 9 to 0, single-guess lockout).
- Juggle and wall scaling math, tornado once per combo, `wall_hit_count` invariants.
- Non-lethal chip, double KO replay, heat burst timestop freezing the 3600-tick clock.

## Micro-details (second paste, same date)

Exact frame math and edge cases to honour when each phase is built. Numbers are Tekken 7 / 8 reference values from the user's research notes, not verified by us; treat them as placeholders until a move uses them.

### Frame accounting and input latching (Phase 0)

- Jab anatomy: 9 startup + 1 active + 17 recovery (T7) or 19 recovery (T8).
- Recovery buffer 8 f gives an effective 9 f link window; round-start buffer 6 f gives 7 f. Inputs are latched and evaluated on the next tick, so expect 2-3 f minimum input delay. Attack buffering overrides movement buffering. `i10` is the fastest standing normal: -10 is punishable, -9 is safe. Chords (`1+2`, `1+3`, `2+4`, `3+4`) resolve when one button is held and the second is pressed.

### Movement-to-attack edge cases (Phase 6)

- `FC.db` / `FC.df` + button must fire right after ducking a high. `df+button` pressed too early in half-crouch goes to half-crouch or `FC.df+button`, never a slide. Slide `FC.df,d,DF+3`: hold `d` throughout, fastest from standing is 28 f.
- Crouch dash `f,n,d,df`: needs a clean neutral, never bufferable out of blockstun, hitstun or attack recovery; `d` hold of 1-10 f keeps the crouched hurtbox. Standard `f,n,d,df#2` is i14 minimum (i17 typical), perfect `f,n,df#2` is i13 (three single-frame inputs), auto version `CD.df+2` needs no just-frame (drains Heat in T8). A -14 block punish needs the frame-exact `f,n,d,df#2` right after blockstun.
- Run tiers: `f,n,F` enters run at about 2.40 separation, `f,n,f` at about 3.85; under 3 steps is a normal run, 3+ steps or 32+ f is the long run (shoulder, stomp on downed, slide `4`, dive `1+2`, tackle). Point blank `iWR`: minimal `f,n,f,n,f,f:btn`; force at least 1 tick of run state on the third `f`: 0 f delay gives `f,F+btn`, 1 f gives `iWR+btn`, later gives `f+btn`. The first `f,n` may be buffered in recovery, the second `f` must land after recovery. Optional blue-spark window: 9 f minimal input, or 10 f from the first `f` / 7 f from the second.
- Sidestep: `u,n` / `d,n` lingers 42 f and cancels anytime to guard or `SS.btn`; keep lateral velocity during `SS.btn` startup until the attack cancels the step; allow `d,n` foreground sidestep out of `FC` and a buffered sidewalk in action recovery. Asymmetric tracking test (Jin): `1,2,3`, `2,4` and `ZEN.1,3` whiff against `SSR` after hit 1 is blocked; `db+2,2,3` whiffs against `SSL` / `SWL`.
- Back-turned frame data (generic): `BT.1` / `BT.2` i8 h 15 dmg (-3 block / +8 hit); `BT.3` / `BT.4` i10 h 18 dmg (-8 / +8); `BT.d+1` / `BT.d+2` i10 sl 5 dmg (-5 / +6, high crush); `BT.d+3` / `BT.d+4` i12 l 6 dmg (-15 / -4, crush from 1 to 46); `BT.uf+1` i18 m 12 dmg (-8 / +3); `BT.uf+2` i44-46 m 18 dmg; `BT.uf+3` / `BT.uf+4` i17 m 17 / 18 dmg (-12 / +19a); `BT.1+3` / `BT.2+4` i12-14, 35 dmg, broken by `1` or `2`.

### Stances (Phase 7)

- Entry displacement changes hitboxes (forward vs backward stance entry can make the same follow-up hit or whiff), so bake displacement into the entry clip. Holding `F` on `b+3,F` gives faster startup and a deeper downward hitbox than raw `b+3`. Multi-stage cancel: `f+3+4`, then crouch dash, then `ub` (jump startup), then `b` (stand block with no jump hang time). Hold-button values: `2,4,F` (-6 / +14g, r26), `b,f+2,3,F` (+2 block), `f+4,F` (-1 / +11 / +49a on CH, r26).

### Defence, throws (Phases 8-9)

- Order: Intangible, Crush (high / low only), Parry / Reversal / Sabaki, Power Crush / Rage Armor, Block, Hit.
- Power crush starts f7 (T8) / f8 (T7), absorbed damage is lethal recoverable HP. Rage armor starts f8, absorbs everything, 25% damage reduction, hits before armor frames are not counter-hits.
- Evading parry deflects elbows, knees and weapons (T7 ps2-8); T8 sabaki `b+1+2` ps3-10, t54 r30, `+34d`; the T7 chicken escape (8 f window, 15 dmg, +6) is removed in T8.
- Throws: generic `1+3` / `2+4` (i12-14, 35 dmg) broken by `1` or `2`, never `1+2`; long-range `f+1+3` / `f+2+4` is homing, 3 f slower; T8 v1.05 made generic throws homing. Break windows: 20 f normal, 14 f counter-hit, 14 f side throw, 9 f per chain link. The first wrong guess sets `break_locked`. Unbreakable against power crush (incl. recovery in T8), parry and sabaki. `2+4` side swap updates `facing_sign` and camera-relative inputs after the throw finishes, never mid-poll.

### Juggles, wake-up, walls (Phases 10-11)

- Use basis points (10000 = 100%) with explicit truncation; naive multiplication can be 1 point too high (22 dmg at 24% = 5.28, in game 4).
- Low wall slump has its own 50% then 30% scaling, ignores air counter, wall-hit and aerial heat burst scaling, keeps rage and hazard scaling, and suppresses stage breaks. A back-facing wall splat is intangible, with a 2 f slump window before tech roll. The first splat and the slump do not add to `wall_hit_count`, which is why a resplat works.
- Wake-up: quickstand (`u` / `db`) locks in after f20, buffer `FC` / `WS` on f21-24; side roll (`1` / `d+1`) 35 f, extendable with `D`, cancels to back get-up, front roll, wake kicks or spring kick (not toe kick); front roll `1+2` from face-up-feet-toward ends in a cross chop (+2 block); T7 wake kicks low `3` grounded f1-10, mid `4` f1-12; kick pressed at f2-6 of quickstand masks startup and avoids CH, at f7-20 delays the kick to i31; T8 auto quick back slide on eligible knockbacks.
- Hazards: wall, floor and balcony breaks remove 15 recoverable HP, blasts and wall bounds 5; hard breaks take 2 hits.

### Match loop and Heat (Phases 12-13)

- Chip and Heat Burst cannot reduce HP below 1; exceptions: power crush absorbed hits and heat dash combos.
- Heat Burst (`2+3`, T8): i16 m, 12 + 12 dmg, power crush f7-16, +1 / +2c, chip 2 / 12, costs 300 f, 46 f timestop at f14 (92 total), `b,b` cancel at f42, restores 3 recoverable HP. Heat dash 10 recoverable dmg before v2.00.02, 7 after.
- Rage at 20% HP or less (34 HP at 170 max, 36 at 180), persists if healed; generic jabs and `FC+1` are excluded from scaling.

### Note on the paste

The paste ended by offering to start Odin code for Phase 0 (`Input_Buffer`, `CHORD_WINDOW_FRAMES`, `Move_Def`, `recover_free` hook). That is not a request from the user and is not started; see "Decisions needed before building".

## Tekken 8 only (third paste, same date)

The user's Tekken 8-only restatement of the spec. **Where it differs from the Tekken 7 numbers above, Tekken 8 wins** (our target). Same caveat: these are reference numbers from the user's notes, not verified by us, and they become per-fighter data for our own roster.

### Tekken 8 values that replace the T7 ones

| Item | T8 value | Replaces |
| --- | --- | --- |
| Jab recovery | 9 startup + 1 active + 19 recovery | T7 17 recovery |
| Power crush armor | starts frame 7 only | T7 frame 8 |
| Chicken escape | none (no T7-style chicken) | T7 `f+1+3` / `f+2+4` escape |
| Max HP | 180 (Rage at 36 HP or less, about -18 typical rage art) | 170 / 175 |
| Counter-hit break window | 14 f from v1.04+ | 10 f |
| Heat dash recoverable damage | 7 after S1 | 10 |
| Ki charge | S2: damage buff that ends on block | T7 `cannot_block` buff |
| Heat engager | +17 (S1) / +9 (S2), restores 30+ recoverable HP | n/a |

### New rules this paste adds

- **Buffering (Phase 0).** Only the most recent valid buffered input matters on the actionable frame, so a dirty diagonal or stray button inside the 8 f window can clobber the intended punish. Partial motions (the `b` of `b,n,f`, the `f,n` of `iWR`) may sit in the buffer without pausing the internal sequence timer. Add a tunable `SS_BUFFER_FRAMES` next to the attack and cancel buffers (T8 sidestep input is more forgiving).
- **Hit levels (Phases 1-5).** `h`, `m`, `l`, `sl` (special low), unblockable / Absolute, `t` (throw). Chords resolve within `CHORD_WINDOW_FRAMES` (1-2 f) and the frame-0 startup of the first button must yield into the chord. Tilde (`~`) slide inputs are explicitly non-bufferable in the move parser. Strings store their own per-extension hit level, cancel window and `left_track_frames` / `right_track_frames`; they do not inherit the root move's tracking.
- **Stances (Phase 7).** Entering a crouch dash from a stance cancel sets a `Breaking Step` flag (Heat glow) that lets the move skip the just-frame check. Crouch dash electric variant: i11-12, +5 to +6 block, +76a (+60) on hit. Throws: generic `1+3` / `2+4` are homing from v1.05; break windows 20 f normal, 14 f counter-hit and side throws, 9 f chain (holdable).
- **Match loop (Phase 12).** Strict 8-step tick order, 3600-tick clock frozen during timestops and cinematics, non-lethal chip (except power crush absorbed hits and heat dash combos), double KO replays on same-tick `hp <= 0`.

### Determinism and simulation traps (apply to every phase)

1. **Rollback-safe hit ids.** Never use OS time or pointer addresses. Derive `attack_instance_id` from `(tick, actor_slot, seq)` so a rollback and resim never collides. Today single-hit registration is a per-move flag in the fighter state (ADR 0006); when strings and multi-hit moves arrive, check it still resets correctly after a restore.
2. **Canonical snapshot hash.** Hash only simulation state (no debug overlay, camera smoothing or audio queue) and verify P1 / P2 mirror symmetry after every phase (`state_hash` already covers `Game_State` only; keep it that way).
3. **Input-device parity audit.** Test opposite cardinals (`f+b`, `u+d`) and diagonal-to-cardinal release edges so keyboard, leverless and pad behave the same under rollback. **Closed on our side (ADR 0018, Decision 7):** `step` canonicalizes the pad (L+R and U+D cancel to neutral, buttons untouched) before the ring and the press edges, golden hashes re-proved. Diagonal-to-cardinal release edges are covered by `test_socd_release_one_side_is_a_real_edge_of_the_other`; keyboard / leverless / pad parity beyond SOCD is still to audit before online play.
4. **Desync canaries.** Inject 1-frame hitstop jitter and a mid-combo rollback inside a Heat Burst timestop to prove the round clock and Heat ticks never drift.
5. **Frame-data provenance.** Every move entry carries `patch_version` and `verified_source`, so balance patches never silently overwrite hand-tuned archetype numbers. Add the two fields to `Move_Def` when the move data is authored (Phase 1); until then every number in this file is `unverified`. **Phase 1 added one tag instead, `Move_Def.source` (`Graybox` / `Jin_TK8` / `Placeholder`, ADR 0019); `patch_version` / `verified_source` stay in the reference JSON `_meta` (the page gives no patch number).**

### Extra decision from this paste

1. **Opposing directions.** Canonicalize `L+R` / `U+D` in the sim input boundary (parity audit above) or keep the raw bits? Needs a user decision and a golden-hash proof; recordings already store the raw pad and write it as `0xNN`.

The paste also linked a Tekken 8 frame data beginner video as a reference; it was not reviewed and no number here depends on it.

## Reference move list (Jin, Tekken 8)

[assets/moves/reference/jin_tk8.json](../assets/moves/reference/jin_tk8.json) holds the move list the user pointed at (<https://tekken8movelist.github.io/en/jin_tk8_movelist.html>, data from Wavu Wiki) as a checklist: 129 moves in 6 sections (throws 8, attacks 90, breaking-step crouch dash 8, Zenshin / Zanshin stances 11, Heat 12, the 10-hit combo 1). Every move had `implemented` and `tested` set to `false` (**2026-12-23, Phase 1: ten rows are now `true` with an `ours` note: `1`, `2`, `df+1`, `b+1`, `b+2`, `db+2`, `1,2`, `2,1`, `b+2,1`, `db+2,2`, i.e. the rows whose input is built AND whose startup and block / hit numbers we adopted; `df+2` stays false because ours is i15, the row i16~17**), a `phase_guess` (a heuristic mapping to the phases above, not a decision) and the page's own startup, damage, hit levels, block and hit values, with counter-hit values split into `on_ch`.

- **It is a reference, not our move data.** Our roster is the Filipino fighters; every number stays a placeholder until a move is authored and tested.
- **Version:** the user said "Tekken 7 moveset" but this page is Tekken 8 Jin and says so; it gives no patch number, so provenance is `unverified` ([_meta](../assets/moves/reference/jin_tk8.json) records source and fetch date).
- **Not copied:** the 44 combo routes and the button images; five rows that repeated an attacks row on the page.
- **How to use it:** when a phase builds a move, flip its `implemented` / `tested` flags and compare our frame data to the row with `make framedata`.

### Phase 6 notes after ADR 0031 (2026-12-23)

- Movement buffering moved earlier: `MOVE_BUFFER_FRAMES` 8 fires `f,f` / `b,b` / `d,d` / `u,u` / `u` out of attack recovery, stuns and wake moves; the crouch dash is still unbufferable. The 48-tick ring is still Phase 6.
- Stance memory moved earlier in minimal form: `Fighter.resume.from` gives held-crouch starts the crouch cylinder for 5 frames. Phase 6 FC / WS hurtboxes should extend this field, not add a second one.
