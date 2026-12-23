# System: Grounded states, tech rolls and wakeup (Tekken-style okizeme)

**Status: BUILD STEPS 1-5 BUILT (2026-12-22 / 23, ADR [0009](../decisions/0009-knockdown-and-grounded-states.md) knockdown loop, ADR [0010](../decisions/0010-wakeup-rolls-and-tech-rolls.md) wakeup / rolls / tech rolls / wake attacks). Built: the knockdown loop, getting up (a tap of f / b / u / d rolls once at once, a 2nd tap = 2 rolls, d/b crouch rise, b-tap + b-held backdash; the 8 f pending buffer was removed 2026-12-23) with guard buffering, tech rolls in the `Kd_Bounce` window (`can_tech`), the four wake attacks (**built ahead of schedule**: the user asked for movement only in this pass; they are placeholders and can be left out of play-tests), geometry-based invulnerability, debug keys 1-5, the rig animations and the on-screen state label (F5). Roll taps (one tap = one roll, double tap = two; hold-to-keep-rolling was tried and removed) added 2026-12-23, ADR [0012](../decisions/0012-roll-chaining-and-crouch-movement.md), section 6d. NOT built: per-character wakeup variants, wall / corner recovery.** Original spec pasted by the user on 2026-12-22; build order in section 7. Frames are 60 Hz. `u` = +z = background (`-t`), `d` = -z = foreground in this document, matching the sim convention (movement.md). Names in `CAPS` are future `Fighter_State` values; every one needs a handler row in `STATE_TABLE` (ADR 0007).

## 1. Grounded orientations (4 states)

When knocked down, the fighter lands in one of four flat states:

| State | Meaning |
| --- | --- |
| `FUFA` | Face Up, Feet Away (head toward opponent) |
| `FDFT` | Face Down, Feet Toward (standard front flop) |
| `FUFT` | Face Up, Feet Toward (back flop facing opponent) |
| `FDFA` | Face Down, Feet Away (stomach flop facing away) |

Phase 1 graybox may alias `FUFT/FUFA` and `FDFA/FDFT` visually while keeping four enum values for later wakeup animations and attack properties (the orientation decides which wakeup attacks are legal, section 4).

## 2. Impact tech roll (ukemi, before settling flat)

Pressing a button during the 6-8 f landing/bounce window skips the grounded state completely:

| Input on landing | Action | Direction / feel |
| --- | --- | --- |
| `1` or `2` (left/right punch) | `TECH_ROLL_L` | Quick lateral roll to the background (`+z` / `-t`), brief invulnerability, stands immediately into `NEUTRAL`. |
| `3` or `4` (left/right kick) | `TECH_ROLL_R` | Quick lateral roll to the foreground (`-z` / `+t`), brief invulnerability, stands immediately into `NEUTRAL`. |
| `u` (plain Up press, no tech button on the same frame) | `QUICK_STAND` | QUICKSTAND (ADR 0012): skips the grounded state, rises in 12 f with no roll (lockout, no movement), then the end-of-recovery rule. Same window (frames 0..6) and `can_tech` condition as the tech rolls; `1 2 3 4` and `b` win on the same frame. |
| `b` (back) | `QUICK_BACK_ROLL` | Compact backward roll directly into standing guard (only if the attack property allows tech). |

## 3. Standard wakeup and recovery (from any grounded state)

Once settled flat (`FUFA` / `FDFT` / `FUFT` / `FDFA`):

| Input | State / action | Behavior |
| --- | --- | --- |
| `u` (tap or hold) | `SIDE_ROLL_L -> WAKE_STAND` | ONE side roll to the background (`+z`), starting 1 f after the press, then stands (u still held after the stand-up: `PRE_JUMP -> JUMP`). A second `u` tap while that roll runs = a second roll. `u/b` is the same (u wins, diagonal back is not a roll input). |
| `d` or `d/b` (tap or hold) | `WAKE_CROUCH` | Down is the low shield, NOT a roll: rise into a crouch 1 f after the press (`CROUCH` / `CROUCH_BLOCK` while held). |
| `f` (tap or hold) | `ROLL_F -> WAKE_STAND` | ONE roll forward along the radial axis toward the opponent (starts 1 f after the press), then stands (f still held: walks forward). Second `f` tap while it runs = second roll. |
| `b` (tap or hold) | `ROLL_B -> WAKE_STAND` | ONE roll backward away from the opponent, then stands (b still held: `GUARD`). Second `b` tap = second roll; a second `b` HELD 7 f cancels into `WAKE_BACKDASH`. |
| `u/f` (both keys within 1 f) | `ROLL_FL -> WAKE_STAND` | **Diagonal roll** forward + background: radial part toward the opponent plus lateral part to `+z`, 24 f, total length = Roll_F's 1.1 m. |
| `d/f` (both keys within 1 f) | `ROLL_FR -> WAKE_STAND` | **Diagonal roll** forward + foreground (`-z`). |
| `1` (tap) | `SIDE_ROLL_L -> WAKE_STAND` | Single-tap background side roll (same as `u`), at once. |
| `d+1` | `SIDE_ROLL_R -> WAKE_STAND` | Single-tap foreground side roll, at once. The ONLY foreground side roll: plain `d` crouches. |
| no input | `GROUNDED` (stay down) | Stays flat to evade high/mid follow-ups until input or the max grounded timer expires. |

## 4. Wakeup attacks (Phase 2: needs the hit/hurt system, which now exists in combat.md)

| Input (from grounded) | Move | Property |
| --- | --- | --- |
| `3` (left kick) | `WAKE_LOW_KICK` | Sweeping low kick to check approaching opponents. |
| `4` (right kick) | `WAKE_MID_KICK` | Standing-height mid kick to catch crouch-blocking okizeme. |
| `d+3` / `d+4` | `TOE_KICK` | Fast low ankle tap (only from `FUFA` / `FUFT`). |
| `b+3+4` (or `f+3+4`) | `SPRING_KICK` | Dynamic leaping recovery kick that creates mid-range space (`FUFA` / `FDFT`). |

## 5. Implementation rules

1. **(SUPERSEDED by ADR 0012: no pending buffer on the ground, a tap of u / d / f / b rolls at once, see 6d.) Reuse the vertical pending buffer (`VERT_PENDING`, 8 f) while grounded.** Plain `u` and `d` stay briefly in `GROUNDED` before committing to `WAKE_STAND` / `WAKE_CROUCH`, so `u,u` and `d,d` cleanly trigger `SIDE_ROLL_L / R` with no accidental stand/crouch flicker. The existing tap rules (first press must be a quick tap, no other direction in between, movement.md section 2) apply unchanged.
2. **Hold `b` / `d/b` guard buffering on recovery.** Any roll (`ROLL_F`, `ROLL_B`, `SIDE_ROLL_L/R`) checks held `b` or `d/b` on its final frame and goes directly to `GUARD` / `CROUCH_BLOCK` instead of a dead `NEUTRAL` gap.
3. **No `SIDESTEP` mid-roll.** Once a roll commits, it plays out its full duration before control returns (no instant-cancel teleporting). Cancel-table rows must therefore have no row whose source is a roll state before its end.
4. **Placeholder timings (tunable):**

| Move | Frames | Notes |
| --- | --- | --- |
| `TECH_ROLL_L / R` | ~16-18 | landing window 6-8 f |
| `WAKE_STAND` / `WAKE_CROUCH` | ~14-18 | |
| `ROLL_F` / `ROLL_B` | ~22-26 | distance ~1.0-1.2 m |
| `SIDE_ROLL_L` / `SIDE_ROLL_R` | ~20-24 | lateral arc ~0.9-1.0 m |
| `SPRING_KICK` (Phase 2) | ~26-30 | |

## 6. Decisions and remaining gaps

**Decided (user, 2026-12-22; all numbers are tunable placeholders):**

| # | Topic | Decision |
| --- | --- | --- |
| 1 | Tech-roll vs wakeup buttons | The landing tech window (6-8 f) strictly ENDS before the fighter settles flat. Inside it: `1`/`2` = background tech roll, `3`/`4` = foreground tech roll, `b` = quick back roll. Once settled flat: `1` = background side-roll, `d+1` = foreground side-roll (plus the `u,u` / `d,d` aliases), `3`/`4` = wakeup kicks (section 4). |
| 2 | Grounded vs crouch attacks | The grounded states bypass the normal standing/crouch move table, so `d+1` while grounded is a roll and never the crouching `1` attack. |
| 3 | `ROLL_F` / pushbox | Rolls obey the 0.90 m pushbox minimum distance (nobody teleports through or flips sides during Phase 1). |
| 4 | Stay-down limit | `GROUNDED_MAX_FRAMES` = 60 f (1 s), then auto-rise into `WAKE_STAND`. (90 f was the alternative; tune after play-testing.) |
| 5 | Roll invulnerability | Strike-invulnerable against High and Mid during the roll's active frames; Low, Absolute and ground-hitting moves still hit, so okizeme stays fair. |
| 6 | Grounded hurtbox | About 0.3 m tall; hit by Low and Absolute, whiffed by High and Mid. |

**Decided, knockdown (user, 2026-12-22):**

| # | Topic | Decision |
| --- | --- | --- |
| 7 | First knockdown attack | The ABSOLUTE (button 4) knocks down in the first pass, so one guaranteed trigger exercises the whole loop: hit, air arc, bounce, grounded, wakeup. |
| 8 | Landing bounce | A separate short state `KD_BOUNCE` (6-8 f) between touching the ground and settling flat. The tech-roll (ukemi) window is exactly this state, so it never mixes with grounded wakeup inputs (`3`/`4` kicks vs tech rolls). If no tech button is pressed before `KD_BOUNCE` ends, the fighter settles into a grounded orientation. |
| 9 | Air hit reaction | A hit on an airborne fighter (and the knockdown hit itself) puts the target into `AIR_HIT` (launch / air hitstun): small knockback plus an up/down velocity arc until `y == 0`, then directly into `KD_BOUNCE`. |
| 10 | Orientation rule | Data-driven, never random: each knockdown attack row specifies face up / face down (FU/FD) and feet toward / away (FT/FA) relative to the attacker, using the facing at impact. Phase 1 default for the Absolute = `FUFT` (back-flop facing the opponent); `FUFA` is the alternative. One orientation is verified end to end before FD variants are added. |

**Decided, test harness (user, 2026-12-22): "button 1 reset, button 2 reset but I fall forward, button 3 reset but I fall backward, so we can test it".**

| # | Topic | Decision |
| --- | --- | --- |
| 11 | Debug test keys | Three debug keys (number row `1` / `2` / `3`, which the game does not use; the attack keys are U I J K / numpad) for testing the knockdown loop without having to land the Absolute every time: `1` = RESET (both fighters back to the start state), `2` = reset, then knock the fighter down FALLING FORWARD (face down, head toward the opponent = `FDFA`), `3` = reset, then knock the fighter down FALLING BACKWARD (face up, feet toward the opponent = `FUFT`). **Target = P1 by default** (the fighter the user controls falls and lies there; P2 stays idle at the start state, not knocked down); with Shift held the target is P2 (user correction, 2026-12-22). Debug knockdowns stay down `KD_STAY_DEBUG_FRAMES` = 600 f (10 s) so wakeup inputs can be tested in the next pass; a real Absolute hit stays down `GROUNDED_MAX_FRAMES` = 60 f. Debug-only: it is not part of the sim input stream (not recorded for replay), calls a pure sim function `force_knockdown(gs, idx, orientation)` that tests also use, and is shown in the F1 overlay and README. |

**Still open:**

1. **Visual.** The procedural rig (render.md, ADR 0008) needs prone poses for the orientations (Phase 1: `FUFT` first) and the `AIR_HIT` / `KD_BOUNCE` poses.
2. **Numbers to set while building (tunable):** `AIR_HIT` arc (up speed, knockback, duration), `KD_BOUNCE` length (6-8 f), and whether `AIR_HIT` can be hit again (juggle) or is a lockout in Phase 1 (suggest: lockout, no juggle yet).

## 6b. As built (step 1)

**Orientation geometry** (chosen to match the user's key descriptions; the spec's FDFT / FDFA wording is ambiguous, see ADR 0009). `O` = opponent, so "toward" means toward `O`. Local +x = the fighter's facing = toward `O`; the body is thrown AWAY from `O`.

```text
 knocked fighter F, opponent O at the right, F faces right ( -> )

 key 3, FUFT  face UP,   feet TOWARD O, head away     F lies:  head <-----------> feet   O
              (fell BACKWARD)                                    (O) <- feet ... head
 key 2, FDFA  face DOWN, feet AWAY,  head toward O    F lies:  feet <----------> head    O
              (fell FORWARD, on the stomach)
 FUFA  face up,   feet away,   head toward O  (aliased pose: head toward O, face up)
 FDFT  face down, feet toward, head away      (aliased pose: head away, face down)

 top view (z up the page), O to the right of F:
   FUFT:   [head]=====[pelvis]=====[feet]  ->  O      FDFA:   [feet]=====[pelvis]=====[head]  ->  O
```

Head direction: `FUFA` and `FDFA` head toward `O`; `FDFT` and `FUFT` head away. Face up: arms splayed at the sides; face down: arms thrown out past the head (render only; `anim/states.odin` `lying_spec`).

**Frame data** (60 Hz, ground hit, exact, tested):

| Phase | Frames | Notes |
| --- | --- | --- |
| `Air_Hit` | 23 (the hit step is frame 0; the arc returns to `y == 0` on the 23rd step) | launch speed `AIR_HIT_VY` = 11 g = 0.0704 m/f, apex 0.4224 m, knockback 22 x 0.028 = 0.616 m along the radial axis away from the attacker; an airborne victim starts the arc at its current height (longer flight) |
| `Kd_Bounce` | 7 | on the floor, no movement; the future tech-roll window; hurt volume 0.3 m |
| grounded `FUFA/FDFT/FUFT/FDFA` | 60 (real hit) / 600 (`force_knockdown`) | flat, locked, no input read; hurt volume 0.3 m |
| `Wake_Stand` | 16 | lockout; plain rise (no guard-on-rise, no inputs this pass); standing hurt cylinder; then `Neutral` (ground rules run the same step) |
| total | 106 f real hit, 646 f forced | `KD_LOOP_FRAMES` in `tests/sim/sim_suite_kd_test.odin` |

**Rules (decided while building, please confirm):** every state of the loop is a lockout: hits on it are recorded as HIT with no reaction (no juggle, no second knockdown, no stun); the other attacks (1, 2, 3) on an airborne fighter keep the old record-only behaviour; the Absolute launches a grounded, crouching or airborne defender and cannot be blocked; a whiffed Absolute (sidestep, backdash, range) launches nobody; facing is locked from impact to the end of `Wake_Stand`; `KD_BOUNCE` uses the 0.3 m grounded volume, `Air_Hit` the standing volume lifted by `y`, `Wake_Stand` the standing volume; grounded bodies keep the full pushbox and the arena clamp (body push is the normal symmetric / 85-15 rule, nothing teleports, 0.90 m minimum distance holds). Inputs pressed during the loop only survive as the normal 4 f attack buffer / 6 f cancel buffer when `Wake_Stand` ends.

**Debug API** (`src/sim/sim.odin`, NOT part of any input stream, never recorded for replay): `force_knockdown(gs, idx, orientation)` = `Air_Hit` as if hit by the other fighter, stay-down 600 f, orientation must be one of the four grounded states (else `FUFT`); `reset_match(gs)` = `init`. Keys (`src/main.odin`, `debug_key`): `1` reset, `2` reset + target falls forward (`FDFA`), `3` reset + target falls backward (`FUFT`); target P1, Shift = P2; F1 overlay shows the keys, the target and the loop state of each fighter.

**Constants** (`src/sim/fighter.odin` unless noted; values and lines: [movement.md](movement.md) section 13): `AIR_HIT_VY`, `AIR_HIT_KNOCK_SPEED`, `KD_BOUNCE_FRAMES`, `GROUNDED_MAX_FRAMES`, `KD_STAY_DEBUG_FRAMES`, `WAKE_STAND_FRAMES`, `HURT_GROUND_H` (`combat.odin`), the Absolute row of `ATTACKS` (`knockdown`, `orient`, `can_tech`; `combat.odin`). Hashed fields `kd_orient`, `kd_stay` (`fighter.odin`, 4 bytes each; `Fighter` 164 B, `Game_State` 336 B). Handlers: `src/sim/states_knockdown.odin`.

**Was still to build at step 1 (all built since, see 6c / 6d):** wakeup movement, rolls, tech rolls, wake attacks. Still not built: orientation-specific rules beyond the wake attacks (`FUFA` vs `FUFT` are identical in the sim otherwise), distinct FD / FU prone art, a pushbox shape for a lying body.

## 6c. As built (steps 2-5, ADR 0010)

**Final input table: [movement.md](movement.md) section 20.1** (single source: every input while lying, frame counts, distances, labels, tech window, quickstand, wake attacks; tests `make test-cat CAT=wake`, 54 tests, and `CAT=roll`, `CAT=kd`). Priority rows (`WAKE_RULES`): [sim.md](sim.md).

Rules decided while building: (1) rolls end in a full `Wake_Stand` (from a crouch), not directly in Neutral; the end-of-recovery rule is one helper (`recover_free`): `u` held -> `Pre_Jump` (`Wake_Stand` only), `d/b` -> Crouch_Block, `b` -> Guard, else Neutral with the ground rules the same step (so `d` held -> Crouch). Keys held DURING a roll are read only on its last frame. (2) A tap or hold of `f` / `b` / `u` / `d` acts at once, 1 f after the press (ADR 0012; the 7 f hold rule and the 8 f pending buffer of ADR 0010 are gone); a key already held when the body settles counts at once. (3) Wake kick presses resolve 1 f late so `3+4` chords form; the direction must be held now or 1 f ago. (4) Rolls are not lockouts (a Low / Absolute hit interrupts them); `Wake_Stand`, `Wake_Crouch`, `Quick_Stand` and the bounce are lockouts. (5) The debug knockdown is techable; a real Absolute row sets `can_tech`. (6) Tech presses count on bounce frames 0..6 (the landing step is frame 0). (7) A tech roll skips the grounded state entirely. (8) `d+1` on the ground is a roll, never the crouch `1` attack. (9) Rolls and Wake_Backdash are face-free; wake attacks snap the facing once at their start (ADR 0011) and keep it.

**Invulnerability** (decisions 5 and 6): by geometry, `is_low_body` (`combat.odin:158`) gives rolls, tech rolls, Quick_Back_Roll, the Wake_Backdash rise (10 f), the Spring_Kick rise (8 f) and the wake low / mid / toe kick startup the 0.3 m hurt volume: High and Mid whiff, Low and Absolute hit. Explicit flag: `is_invulnerable` (`combat.odin:174`), tech rolls for `TECH_INVULN_FRAMES` = 8 f against every level.

**Constants** (`src/sim/fighter.odin`; values and lines: [movement.md](movement.md) section 13): `WAKE_CROUCH_FRAMES`, `ROLL_FRAMES`, `ROLL_DISTANCE`, `SIDE_ROLL_*`, `TECH_ROLL_*`, `TECH_INVULN_FRAMES`, `QUICK_BACK_ROLL_*`, `WAKE_BACKDASH_*`, `SPRING_KICK_*`, `WAKE_KICK_DELAY`, `KD_NO_TECH`, `KD_STAY_AFTER_ROLL`. Attack rows 5..8 and `can_tech`: `ATTACKS` in `combat.odin`. Rules and handlers: `src/sim/states_wake.odin` (`WAKE_RULES`, `grounded_control`, `recover_free`, `try_tech`). No new hashed field (`Fighter` 164 B, `Game_State` 336 B): `kd_orient` carries the orientation (+ flag `KD_NO_TECH` on `Air_Hit` / `Kd_Bounce`), `kd_stay` the stay time (and the roll ordinal in a roll state; `KD_STAY_AFTER_ROLL` = 1 marks a post-roll `Wake_Stand`), `atk` 5..8 in the wake attacks, `side_dir` the roll side.

**Debug keys** (`src/main.odin` `debug_key`): `1` reset, `2` P1 falls forward (FDFA), `3` backward (FUFT), `4` face UP head TOWARD the opponent (FUFA), `5` face DOWN head AWAY (FDFT); target P1, Shift = P2; `force_knockdown` stays down 600 f. F1 lists state, frame and the last wake input read (`P1 last wake input @frame: FUFT -> Roll_F d=... b=...`); F5 toggles the on-screen state label (name, frame, short animation text) above each fighter.

**Rig** (`src/anim/states_wake.odin`): rise = lying -> kneel -> stand (head height only rises), rolls = one tucked 360 degree somersault about the lateral axis (Roll_F / B, Quick_Back_Roll) or the forward axis (side / tech rolls) while the sim moves the body, kip-up + hop for `Wake_Backdash`, a seated sweep / toe tap / kip-up kick / handspring pose for the wake attacks whose striking foot reaches the hit-volume centre on every active frame (tested).

**Still to build:** per-character wakeup variants, wall / corner recovery, real wake-attack frame data (placeholders), a lying pushbox shape, distinct FU / FD art, behind-the-back attack rules (the back-turned stance is built: [movement.md](movement.md) section 22.1).

## 6d. Rolling on the ground: one tap = one roll, double tap = two (ADR 0012)

Moved: the roll rules (start, timing, hold, double tap, room, state, hits, removed rules, diagonals) are in **[movement.md](movement.md) section 20** and are the single source. Short form: while lying, one tap of `f` / `b` / `u` / `1` rolls once at once (1 f after a plain direction), `u/f` and `d/f` roll diagonally, `d+1` is the foreground side roll, plain `d` / `d/b` crouch, holding never chains, a 2nd tap while the roll runs = a 2nd roll (`ROLL_CHAIN_MAX` = 2, no new field). Tests: `make test-cat CAT=roll` (35 tests, `tests/sim/sim_suite_roll_test.odin`).

## 7. Suggested build order

1. **[BUILT]** Knockdown property on the Absolute attack + `AIR_HIT` + `KD_BOUNCE` + the grounded states (`FUFT` first; the four enum values exist) with the 60 f stay-down timer and the 0.3 m hurt volume, auto-rise `WAKE_STAND` only (no rolls yet).
2. **[BUILT]** Wakeup movement: `WAKE_STAND`, `WAKE_CROUCH`, `ROLL_F`, `ROLL_B`, `SIDE_ROLL_L/R` with the `VERT_PENDING` reuse and guard buffering.
3. **[BUILT]** Tech rolls (`TECH_ROLL_L/R`, `QUICK_BACK_ROLL`) on the landing window.
4. **[BUILT]** `WAKE_BACKDASH`.
5. **[BUILT ahead of schedule]** Wakeup attacks (section 4).
6. Tests in the existing categories (happy/sad/poison/chaos/sync/zero + a `grounded` category), prone poses in the rig, play-test checks in movement.md, ADR for the knockdown model.
