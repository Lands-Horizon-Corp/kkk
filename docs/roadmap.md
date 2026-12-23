# Roadmap: attacks, combat and match loop (Phases 0-13)

- **Status:** plan only, saved from the user's master checklist (2026-12-23). Nothing here is built except what the "Built" column says. All frame numbers below come from the user's checklist (Tekken 7 / 8 style) and are **tuning placeholders**; our own numbers live in [moveset.md](systems/moveset.md) and the sim.
- **Rule:** movement is finished and play-tested by the user; Phase 2 work starts only when the user says go. Every phase ends with a verification gate (tests in the six categories happy / sad / poison / zero / sync / chaos, `make framedata`, `make transitions`, golden hashes proven per frame).

## Where we are

| Phase | Topic | Built today |
| --- | --- | --- |
| 0 | Attack pipeline: frame model, input latch and buffer, `Move_Def`, hit/hurt volumes, single-hit, hit level vs defence, counter-hit | Partly: 4 graybox attacks (`ATTACKS`), startup/active/recovery, hit and hurt volumes, one hit per move, High/Mid/Low/Absolute vs Guard / Crouch_Block / Bt, stun and pushback, 16-frame input ring, 4 f attack buffer, 6 f cancel buffer. Missing: `Move_Def` data, counter-hit, hitstop, `ch_hitstun` |
| 1 | Hand moves (`1`, `2`, directional and WS hands, hand strings) | No (only the graybox buttons 1 and 2) |
| 2 | Leg moves (`3`, `4`, lows, crush flags, homing, leg strings) | No |
| 3 | Hand + foot strings, branch priority | No |
| 4 | Chords (`1+2`, `3+4`, chord window 1-2 f) | No |
| 5 | Attack verification gate (framedata tool, trans audit, tests) | Tools exist for movement; attacks to add |
| 6 | Movement-to-attack hybrids (FC / WS attacks, crouch dash, dash, run, sidestep, jump, back-turned kit) | Movement itself is built (ADR 0012-0015); the attacks off those states are not |
| 7 | Stances and cancel graphs | No |
| 8 | Defence: crush, power crush, rage armor, parries, homing, reversal break | No (geometry crush exists for grounded hurt volume only) |
| 9 | Throws, throw breaks, side switching | No |
| 10 | Juggles, scaling, knockdown, okizeme | Knockdown, grounded poses, wake-up and rolls built (ADR 0009, 0010, 0012); juggles and scaling not |
| 11 | Walls and stage hazards | Arena clamp and wall slide only |
| 12 | Match loop, health, rounds, timer | No. Health, damage and KO were removed on purpose |
| 13 | Rage, Heat, Ki charge (`Ruleset_Config`) | No |

## Decisions needed before building (conflicts with what we have)

1. **Health and damage.** Phase 0, 10, 12 and 13 assume HP, damage, chip and KO. On 2026-12-22 the user chose "just blocking, no health" and it was removed (ADR 0006 amendment). Confirm that health returns at Phase 12, or keep the game health-free.
2. **Hit levels.** The checklist uses `h m l sl unblockable throw`. We have `High / Mid / Low / Absolute` (Absolute = unblockable, still evadable). Decide whether to add `sl` (special low) and `throw` as new levels.
3. **Buffers.** The checklist says 8 f recovery buffer and 6 f round-start buffer. We have `ATTACK_BUFFER_FRAMES` 4, `CANCEL_BUFFER_FRAMES` 6 and 16-frame input history. A 48-tick ring is asked for in Phase 6 (ours is 16).
4. **Movement numbers.** Checklist: sidestep linger 42 f, crouch dash `f,n,d,df`, full crouch 11 f. Ours: sidestep 18 f / 1.0 m, crouch dash 14 f, full crouch 11 f (matches). Confirm 42 f means a cancellable linger, not the move length.
5. **Character data.** Examples are Jin's. Our roster is the Filipino historical set, so each move number is an archetype default to retune per fighter ([moveset.md](systems/moveset.md)).
6. **Just frames.** Phase 6 needs an exact-tick matcher (`df#2`). Ours matches taps inside windows only. This is a new input rule and needs an ADR.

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
- Singles: `1` (i10 h, +1 on block), `2` (i10 h, 0), `d/f+1` (i13 m), `d/f+2` (i15 m, CH launch), `f+2`, `b+2`, `d+1`, `d/b+2`, `WS+1`, `WS+2` (i14 launcher).
- Strings: `1,2` (h,h), `2,1` (h,m), `d/b+2,2` (m,h), `b+2,1` (m,m).

### Phase 2: legs (`3` left kick, `4` right kick)

- Goal: lows, crush flags (`cs` / `js`), homing and tracking, range kicks.
- Singles: `3` (i14 h), `4` (i13 h homing, the first sidestep / sidewalk tracking test), `f+3` (i12 m), `f+4`, `d+3` / `d+4` (l, high crush), `d/b+4` (l), `b+3` / `b+4` (m, CH crumple), `d/f+3` / `d/f+4` (m, forced crouch on hit), `WS+4`.
- Strings: `d+3,3` (l,m), `d/f+3,3` (m,h), `f+3~3` (slide-input timing).

### Phase 3: hand + foot strings

- Goal: mixed levels, branch priority, delay and fuzzy-guard windows.
- Hand to foot: `1,3`, `1,d+3`, `1,2,3`, `1,2,4`, `2,4`, `2,1,4`, `d/f+1,4`, `d/b+2,3`, `d/b+2,2,3`. Foot to hand: `3,1`, `3,1,4`. Stress: `1,3,2,1` and `1,3,2,1,4`.
- Check that `1,d+3` vs `1,3` resolves cleanly and buffered inputs never fire twice.

### Phase 4: chords

- `CHORD_WINDOW_FRAMES` 1-2 f: `1` on frame N and `2` on N+1 resolves to `1+2` (cancels the frame-0 startup of `1`).
- Hand chords: `1+2`, `f+1+2`, `d/f+1+2`, `d/b+1+2`. Leg chords: `3+4`, `d+3+4` (i15 launcher, low crush). `1+3` / `2+4` reserved for throws (Phase 9); `1+4` / `2+3` for Heat Burst (Phase 13). Chords override single-limb normals inside strings and cancels.

### Phase 5: core attack verification gate

- `tools/framedata` emits startup, active, block, hit, CH and crush frames. `trans` audit across Attack to Neutral / Guard / Crouch / Back-turned.
- Tests: 1 f chord forgiveness, multi-frame active dedup, same-frame trade, rollback inside hitstop / hitstun / string cancel, P1 / P2 mirror hash.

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
