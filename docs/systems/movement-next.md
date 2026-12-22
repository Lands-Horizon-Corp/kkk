# System: Remaining non-attack movement (back-turned, landing, crouch-rise buffer, wall slide, crouch-dash chaining)

**Status: SPEC ONLY (2026-12-23). Not built.** The roll-chaining + crouch walk / crouch dash pass (ADR 0012) is built and documented in [movement.md](movement.md) sections 19 and 20; this page is what remains. Scope is movement and state transitions only: no new attacks, hit boxes or damage. 60 Hz. Axes as in movement.md (`f`/`b` radial, `u` = +z, `d` = -z).

## Decisions (user, 2026-12-23)

1. All four items below are wanted, in this order: back-turned stance, landing recovery, crouch-rise buffer + wall slide, crouch-dash chaining.
2. **Behind = the opponent is more than 120 degrees from the fighter's facing** (front 240 degrees stays normal, so an ordinary sidestep never flips anyone to back-turned).
3. Back-turned **reverses the earlier "no behind-the-back rules yet" decision** (facing.md backlog): a back-turned fighter cannot guard.

## Already built, do NOT redo

Directional jumps (`u/f`, `u/b`, diagonal pre-jump 3 f), arena clamp (`ARENA_RADIUS`), roll-end `d` held -> Crouch (`recover_free`), `Rising` (crouch release), `Crouch_Walk` / `Crouch_Dash` (no chaining yet), quickstand, diagonal rolls. Check these before adding anything.

## 1. Back-turned stance (`Bt_Neutral`, `Bt_Walk_Away`, `Bt_Turn`, `Bt_Crouch`)

A fighter whose facing is locked/kept while the opponent orbits behind it (dot(face, dir_to_opponent) < cos 120 degrees) is back-turned.

- No input: stays `Bt_Neutral`; **cannot** Guard or Crouch_Block (all blockable levels hit).
- `b` (toward the opponent): `Bt_Turn` (~10-12 f), rotates `face` to the opponent, ends in Neutral (Guard if `b` still held on the last frame).
- `f` (along facing): `Bt_Walk_Away` (slow retreat, stays back-turned).
- `d`: `Bt_Crouch` (ducks in place facing away).
- `u,u` / `d,d`: sidestep perpendicular to the current facing, stays back-turned.
- Auto-exit: when the opponent orbits back into the front hemisphere, return to Neutral without snapping `face`.

## 2. Landing recovery (`Landing`)

When `y` returns to 0 from any jump enter `Landing` (`LANDING_FRAMES`, 3-5 f, tunable). Last frame buffers held input with no dead Neutral frame: `b` -> Guard, `d/b` -> Crouch_Block, `d` -> Crouch, `f` -> Walk_F.

## 3. Crouch-rise buffer

Releasing `d` / `d/b` from Crouch / Crouch_Block enters a 6-8 f window (`WS_WINDOW_FRAMES`; reuse or extend `Rising`): `b` -> Guard, `d` -> Crouch (`d/b` -> Crouch_Block), `f,f` / `b,b` / `u,u` / `d,d` cancel to Dash_F / Backdash / Sidestep, else Neutral.

## 4. Wall slide

Sidestep / Sidewalk against the arena edge projects velocity tangentially along the boundary so the fighter slides around instead of stopping; no clipping, no drift, no NaN; still obeys the 0.90 m pushbox.

## 5. Crouch-dash chaining

After the first ~6 f of Crouch_Dash: cancel into another Crouch_Dash (`f,n,d,d/f` again), Dash_F, Sidestep, Guard (`b`) or Crouch_Block (`d/b`).

## 6. Full crouch (FC) marker and quickstand (added 2026-12-23 from the Tekken 8 comparison)

- **Quickstand** (stand up with no sideways roll, `u` inside the 7 f `Kd_Bounce` tech window): BUILT in the roll / crouch pass (ADR 0012, `Quick_Stand`, movement.md section 20.1).
- **Full crouch (FC):** Tekken 8 counts a fighter as fully crouched after 11 f of crouching (source: Hotspawn / Ironfist Insights glossary, unverified frame count). Add `is_full_crouch(f)` (crouch held >= `FULL_CROUCH_FRAMES` = 11, tunable; a derived property, no new `Fighter_State`; reuse an existing counter, add a hashed field only if unavoidable) and use it for the crouch-rise buffer (item 3): rising from a full crouch gets the full `WS_WINDOW_FRAMES`, rising from a partial crouch (< 11 f) skips the window and goes straight to Neutral. Tests for the 10 / 11 f edge.
- Still Phase 2 (user scope list): Heat dash / engage, side switching and throw-break swaps, wall splat / carry, character stances, taunts and ki-charge.

## Verification (when built)

`check_invariants` (y/vy = 0 for grounded states, within arena, 0.90 m pushbox), tests in happy/sad/poison/zero/sync/chaos for each item, golden-hash diff with proof, `make test`, `make framedata`, all test categories, fuzz, runs, smoke. Needs a new ADR (next free number), ADR 0011 (facing) update, combat.md (no-guard when back-turned), rig poses (back-turned shuffle / turn).

Review notes kept from the spec review (apply when building): the full-crouch counter must not reset when toggling between Crouch and Crouch_Block (only when leaving the crouch posture); from a partial crouch, `d/b` -> `b` must still go straight to Guard with no dead frame; the 120 degree back-turned boundary needs a tiny hysteresis (strictly greater to enter, smaller to exit) and sync / chaos tests that oscillate right on it so nobody flickers between `Bt_Neutral` and `Neutral`.

## 7. Last non-attack movement item: smooth, fast, compatible transitions

**Status: SPEC ONLY (queued; build after the back-turned / landing / crouch-rise / wall-slide / crouch-dash-chaining pass above).** User, 2026-12-23: all movement state transitions should be smooth, not rough, smooth and fast so it is good in competitive play; transitions to other states should be compatible with other states. This is the last non-attack movement item we want, so it goes at the end: every movement state already exists.

### 7.1 Goal and why

Competitive feel: the time from an input to the first visible motion of the right state is as short as the rules allow, and no state hands over through a dead frame, a one-frame flicker or a lockout longer than its design needs. Today the single `recover_free` helper and the 4 f attack / 6 f cancel buffers do this for the wake moves and the cancel table; the pass makes it uniform for every state pair.

### 7.2 Transition audit (first deliverable)

Build the complete matrix: every `Fighter_State` (42 today) x every input class (each of `f b u d`, the 4 diagonals, `u,u` `d,d` `f,f` `b,b` taps, `f,n,d,d/f`, buttons `1`..`4`, chords, each as press, hold and release; plus "no input") with, per cell: the defined target state, and whether it **cancels** (starts now), **buffers** (starts on the first eligible frame) or **ignores** (lockout). Generate it from the real sim (a tool next to `tools/framedata`, output committed in this file) and flag every gap, dead frame (a step in Neutral / a state with no purpose between two states) and flicker (a state that lasts 1 f and returns). The matrix is the checklist for the rest of the pass.

### 7.3 Rules

1. No dead Neutral frame between movement states: every timed state ends through one end-of-recovery helper (the `recover_free` pattern) that reads the held keys on the last frame and enters the right state directly.
2. Input buffering across state exits is consistent: one tunable look-back per class (today attacks `ATTACK_BUFFER_FRAMES` 4, cancels `CANCEL_BUFFER_FRAMES` 6; decide whether movement edges share the 6), consumed inputs never fire twice.
3. Cancel windows per state (a `cancel_from_frame`) instead of a hard lockout wherever the Tekken reference allows it; a lockout stays only where the design needs it (Attack, stun, knockdown chain), and each has a documented reason.
4. No state a player can get stuck in (every state has a finite exit, proven by the existing bounded-steps tests), and no one-frame flicker states.
5. Facing, hurt volume, invulnerability and the pushbox rule are defined per state and unchanged by the smoothing (golden hashes may move only with a differential proof, as in ADR 0011 / 0012).

### 7.4 Measurable acceptance

- Input-to-first-visible-motion latency in frames for every matrix cell that starts a state, measured by a headless sim harness (like `make framedata`) and cross-checked with the F1 / F2 latency tools; the table goes into movement.md section 10 (generated).
- A new test category `trans` that walks the whole matrix: no dead frame, expected target, expected latency, P1 / P2 mirror, rollback inside a transition; counts added to [tests.md](tests.md).
- Golden-hash proof (per-frame equality with the old tree where behaviour must not change), `make check`, `make test`, every category, `make fuzz`, 3 game runs, `make smoke`, `make framedata`.

### 7.5 Compatibility checklist (every new or changed state)

A state is only done when its page entry defines: (a) entry from which states and inputs, (b) exits (timeout target, cancel rows), (c) buffered inputs and their look-back, (d) invulnerability (flag or geometry), (e) facing rule (ADR 0011 list), (f) hurt volume and whether it blocks, (g) lockout yes / no and why, (h) rig pose and label. The `odin-engineer` agent fills it in; the `code-reviewer` agent rejects a state without it.

### 7.6 Open numbers to tune

Movement buffer look-back (4 / 6 / other), `cancel_from_frame` per state (start from the Tekken-like values in the audit), whether `Rising` (8 f) keeps its lockout or becomes cancellable earlier, `GUARD_FRAMES` (8, placeholder), the latency budget per transition (target: 1 frame between input and the new state, as `d/b` and `d/f` already are).
