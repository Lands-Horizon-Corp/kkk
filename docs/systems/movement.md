# System: Movement spec (design target)

- **Package:** `src/sim` (movement FSM + input edge logic). Implementation notes live in `systems/sim.md`; this file is the **target spec**.
- **Source:** user spec, 2026-12-22. Frame numbers are tuning placeholders at 60 FPS.
- **Status key:** ✅ built (graybox) · 🔧 being built now · ⏳ later (needs input buffer / blocking / hit system)

## 1. Single inputs

| Input | State | Behavior | Status |
| --- | --- | --- | --- |
| neutral | NEUTRAL | Stand, auto-face opponent, instant stop (no sliding) | ✅ |
| `f` hold | WALK_F | Walk toward opponent (radial) | ✅ |
| `b` hold | WALK_B | Walk away; **auto-blocks HIGH & MID** | ✅ walk / ⏳ block |
| `d` tap/hold | CROUCH | Lower hurtbox at once (ducks HIGH); stays while held | ✅ state, hurtbox ⏳ |
| `d` release | RISING (ws) | 8f transition back to NEUTRAL | ✅ |
| `d/f` hold | CROUCH | Crouch in place (forward-leaning for d/f normals) | ✅ state only |
| `d/b` hold | CROUCH_BLOCK | Lowered hurtbox, auto-blocks LOW | ✅ state, blocking ⏳ |
| `u` tap/hold | PRE_JUMP → JUMP | 6f pre-jump, then vertical short hop | ✅ |
| `u/f` | PRE_JUMP → JUMP_F | 6f pre-jump, forward low-arc hop (evades LOW) | ✅ |
| `u/b` | PRE_JUMP → JUMP_B | 6f pre-jump, backward low-arc hop (evades LOW) | ✅ |

## 2. Sidestep & sidewalk (double-tap vertical)

| Input | State | Behavior | Status |
| --- | --- | --- | --- |
| `u,u` | SIDESTEP_L (background) | 2nd `u` inside the 6f pre-jump cancels the jump into sidestep along the tangent | ✅ |
| `d,d` | SIDESTEP_R (foreground) | Lateral step into the foreground around the opponent | ✅ |
| `u,u(hold)` | SIDEWALK_L | Continues from sidestep into circular orbit until released | ✅ |
| `d,d(hold)` | SIDEWALK_R | Same, foreground | ✅ |

## 3. Dashes & run

| Input | State | Behavior | Status |
| --- | --- | --- | --- |
| `f,f` | DASH_F | Forward burst (~14f) | ✅ |
| `f,f(hold)` | DASH_F → RUN | Hold `f` after dash = sprint (wr) | ✅ |
| `b,b` | BACKDASH | Hop/slide back (~18f) for whiff spacing | ✅ |

## 4. Cancel chains (the input buffer/FSM must support these)

| Chain | Name | Rule | Status |
| --- | --- | --- | --- |
| `b,b → d/b → b,b → d/b` | Simplified KBD | Cancel BACKDASH recovery (frame 8+) into CROUCH_BLOCK, chain another backdash | ✅ (Backdash@8 -> Crouch_Block; b,b from Crouch/CB/Rising -> Backdash) |
| `b,b → u,u` / `d,d` | Backdash → sidestep | Cancel backdash recovery into sidestep | ✅ (Backdash@8) |
| `u,u → b` / `d,d → b` | Sidestep block | Cancel SIDESTEP (frame 6+) into standing guard | ✅ (Sidestep@6 -> Guard state) |
| `u,u → d/b` / `d,d → d/b` | Sidestep crouch block | Cancel into crouch guard | ✅ (Sidestep@6) |
| `u,u → f,f` / `d,d → f,f` | Sidestep → dash | Evade, then dash in | ✅ (Sidestep@6) |
| `u,u → b,b` / `d,d → b,b` | Sidestep → backdash | Evade while opening distance | ✅ (Sidestep@6) |
| `f,f → b` | Dash guard (fake approach) | Cancel DASH_F (frame 5+) into standing guard | ✅ (Dash_F@5 -> Guard state) |
| `f,f → d/b` | Dash crouch block | Dash into low guard | ✅ (Dash_F@5) |
| `f,f → u,u` / `d,d` | Dash sidestep | Close distance, step offline | ✅ (Dash_F@5) |
| `f,f(hold) → b` | Run stop guard | Halt RUN into block | ✅ (Run>Guard needs f released same frame) |
| `f,f(hold) → u,u` / `d,d` | Run → sidewalk | Sprint into orbit | ✅ d,d only; u,u ⏳ (first Up with f held is a diagonal jump) |
| `d → release → f,f` | Crouch → dash | RISING (ws), then dash | ✅ (Rising cancellable into Dash_F) |
| `d → u,u` / `d,d` | Crouch → sidestep | Step out of crouch | ✅ (Rising>Sidestep) |
| PRE_JUMP `u` → `u` | Pre-jump cancel | 2nd `u` in frames 1–6 cancels into SIDESTEP_L | ✅ |

## Differences vs. current graybox (to resolve)

1. **Cancel windows:** today dash/sidestep/backdash are full lockouts. The spec needs per-state cancel frames (backdash 8+, sidestep 6+, dash 5+). Needs a per-state "cancel from frame N into {states}" table (data, not code branches).
2. **Input buffer:** chains like `b,b → d/b → b,b` need the 16-frame ring buffer + motion detection (planned Phase 2). The minimal tap tracker will not be enough.
3. **Blocking:** `b` / `d/b` auto-block, RISING hurtboxes and crouch hurtbox need hit/hurt boxes (not built).
4. **Naming/sign:** spec says Up/background = `-t`, Down/foreground = `+t`; sim defines Up = +z = `perp(P1.face)` into the screen. Same behavior, different labels. Keep the sim definition; treat the spec's sign as naming only.
5. **Frame counts:** dash 14f / backdash 18f here vs. current constants (dash 16f). Confirm by feel, then update.
6. **Jump shape:** spec says "low-arc short hop" (evades LOW). Tune jump apex/airtime so it is short, not a full jump.
7. **Double-tap asymmetry:** `d,d` window 12f, `u,u` window = pre-jump length (6f). May feel tight; report after first play.

## Next steps (suggested order)

1. Finish 🔧 items (crouch/jump/double-tap), play-test feel.
2. Build the 16-frame input ring buffer + per-state cancel table (Phase 2).
3. Add hit/hurt boxes, then blocking and crouch hurtbox.

---

# Rules v2 (user spec, second revision, 2026-12-22)

Axes: **radial `r`** = line between fighters (`f` toward, `b` away); **tangent `t`** = depth axis perpendicular to `r` (spec: `u` = background = `-t`, `d` = foreground = `+t`; the sim labels Up as +z/`perp(P1.face)` — same behaviour, label only).

## Timing rules

| Rule | Value |
| --- | --- |
| Crouch | immediate hurtbox lowering while `d`/`d/b` held; release enters RISING (ws) **8f** |
| Pre-jump | **6f**; 2nd `u` inside it cancels into SIDESTEP_L |
| Sidestep | **18f** arc orbiting the opponent |
| Double-tap window | **≤ 10f** between taps (of Neutral) |
| Tap vs hold | **≤ 6f = tap, ≥ 7f = hold** |
| Stop | zero inertia/sliding returning to NEUTRAL |
| Dash F | **14f**, 2.4x walk speed |
| Backdash | **18f**, 2.6x walk speed |
| Run | 2.8x walk speed |

## Run / sprint distance rules

| Rule | Condition | Behaviour |
| --- | --- | --- |
| Start sprint | `f,f(hold)` and `dist > 2.5 m` (`RUN_MIN_DIST`) | DASH_F then RUN while `f` held |
| Short-range double-tap | `f,f(hold)` and `dist <= 2.5 m` | DASH_F then WALK_F (no sprint) |
| Auto-exit close | in RUN and `dist <= 1.2 m` (`RUN_STOP_DIST`) | RUN → WALK_F if `f` held else NEUTRAL; sets **6f** `wr_grace_frames` |
| Pushbox clamp | WALK_F or RUN and `dist <= 0.90 m` | radial velocity clamped to 0 (no clipping/running in place) |

## Facing & collision

- Auto-facing updates in: NEUTRAL, WALK_F, WALK_B, CROUCH, CROUCH_BLOCK, SIDESTEP, SIDEWALK, RUN. **Locked while airborne (JUMP).**
- Pushbox: cylinder radius **0.45 m**; resolve overlaps symmetrically along `r` every tick.

## Delta: v2 spec vs. current implementation (what changing it means)

| Item | Spec v2 | Built now (`sim.odin`) |
|---|---|---|
| Double-tap window | 10f | ✅ 10f (u,u = 8f pre-jump) |
| Tap/hold threshold | ≤6 tap, ≥7 hold | ✅ `hold_age` (sidestep vs sidewalk, dash vs run only) |
| Sidestep length | 18f | ✅ 18f (1.0 m) |
| Dash F | 14f, 2.4x walk | ✅ 14f, 0.108/f |
| Backdash | 18f, 2.6x walk | ✅ 18f, 0.091/f |
| Run | 2.8x walk, distance rules, `wr_grace_frames` | ✅ 0.126/f, 2.5/1.2 m rules, counter (no-op) |
| Pushbox | radius 0.45 (0.90 m apart) | ✅ 0.45; body push 85/15 by role (supersedes clamp) |
| RISING | 8f after crouch | ✅ 8f |
| Air facing | locked in JUMP | ✅ locked at takeoff |
| Sidestep → Sidewalk | spec gives no frame rule | ✅ hold ≥7f switches early; else held dir at expiry |
| Input ring buffer | 16 frames, helpers | ✅ `input_hist` in Fighter, `pressed_within`/`double_tap`/... (sim.md) |
| Cancel table | data rows, from_frame, buffered input | ✅ `CANCEL_TABLE`, `CANCEL_BUFFER_FRAMES` 6, consumed on use |
| Standing guard | state only | ✅ `Guard` (8f, no blocking) |
| Held Up | keeps jumping unless sideways | ✅ `RE_JUMP_FRAMES` 3 re-jump |

## Inconsistencies / questions in v2

1. Double-tap window 10f vs pre-jump cancel 6f: for `u,u` the effective window is 6f. Intended? (Players may want ~10f for Up too: would need a longer pre-jump or a "jump commits later" rule.)
2. v1 said `d,d` window 12f; v2 says 10f for all taps: confirm 10f.
3. "Tap ≤ 6f vs hold ≥ 7f": what does the distinction change? (Sidewalk starts when the second tap is *held* ≥ 7f? Needs a precise rule.)
4. `wr_grace_frames`: what does the 6f grace do (block re-entering RUN? allow dash cancel)? Undefined.
5. Walk speed baseline not given: needed to turn "2.4x / 2.6x / 2.8x" into constants (current walk speeds are in `sim.odin`).
6. RUN start distance is checked when? (At dash start, or continuously while `f` held?)
7. Cancel chains: same as section 4 above; still need the input ring buffer.

## Answers to the v2 questions (user, 2026-12-22)

1. **Up double-tap window:** widen the vertical pending window so `u,u` cancels reliably. Chosen: **8f** (tunable; 10f is the alternative that matches the double-tap window). Pre-jump length and cancel window are the same constant (`PREJUMP_FRAMES = 8`).
2. **Tap (≤6f) vs hold (≥7f)** is used ONLY to tell SIDESTEP vs SIDEWALK (on the 2nd `u`/`d` press) and DASH_F vs RUN (on the 2nd `f` press). Everything else reacts normally.
3. **`wr_grace_frames` (6f):** reserved for Phase 2 attacks (while-running moves right after auto-exit at 1.2 m). Phase 1: keep the counter decrementing as a no-op.
4. **Run distance (2.5 m) is checked ONCE** at the DASH_F → RUN transition (frame 12). In RUN, stay until `f` is released or `dist <= 1.2 m`.

## Patch / addendum (user, 2026-12-22) — overrides earlier text where it conflicts

- **Vertical pending buffer** (prevents accidental crouch/jump on a double-tap): `VERT_PENDING_UP = 8f`, `VERT_PENDING_DOWN = 8f`. The fighter **stays standing** during pending frames. A 2nd `u`/`d` inside the window cancels at once into SIDESTEP_L / SIDESTEP_R with zero jump/crouch frames. **Exception:** `d/b` pressed directly bypasses the pending window: instant CROUCH_BLOCK on frame 1.
  - Consequence: crouching from standing now starts after the 8f pending window (feel risk: ducking a HIGH is delayed). Review on first play.
  - Supersedes: "`d` = immediate crouch" (section 1) and "first `d` enters Crouch immediately".
- **Double-tap window:** 10f for `f,f`, `b,b`, `d,d`; for `u,u` it equals `PREJUMP_FRAMES` (8f, replaces 6f).
- **Speeds** from current walk speeds (`walk_f = 0.045/f`, `walk_b = 0.035/f`): dash 2.4x = 0.108, backdash 2.6x = 0.091, run 2.8x = 0.126.
- **Crouch → sidestep:** release `d` from CROUCH and tap `d` again within 10f → SIDESTEP_R directly.
- **Jump:** placeholder ~26f total airtime, low short-hop arc (tunable in ImGui later).

## Addendum: continuous sideways rule (user, 2026-12-22)

While in SIDESTEP_L (`u`) or SIDESTEP_R (`d`), as long as the sidestep is active:
- **Hold the same direction** → SIDEWALK when the sidestep ends; orbit until released.
- **Tap the same direction again** → refresh/re-trigger SIDESTEP (or SIDEWALK on the next frame) so rapid tapping keeps sliding sideways without dropping to NEUTRAL, jumping or crouching.
- **Skip `VERT_PENDING` while already sideways:** extra `u`/`d` presses in SIDESTEP/SIDEWALK bypass the 8f pending window (no jump/crouch flicker mid-orbit).
- **Release / neutral:** stops cleanly when the current sidestep finishes (immediately if in SIDEWALK).
- Opposite direction mid-orbit: switches the orbit (existing sim rule; documented in `sim.md`).
- Implementation choice (engineer, to confirm): re-trigger restarts the full 18f arc.

## Addendum: diagonal jumps (user, 2026-12-22)

`u/f` and `u/b` skip `VERT_PENDING_UP` (a double-tap can't be done diagonally): if `f` or `b` is already held on the frame of the `u` press edge, takeoff follows a short `PREJUMP_DIAG_FRAMES` (default 3, interpretation, tunable). Plain `u` keeps the 8f pending/pre-jump with the `u,u` → sidestep cancel. A direction pressed after `u` does not change the choice.

## Doc cleanup TODO

After play-test and final tuning: merge Sections 1–4, Rules v2, Answers and the Patch into one table of final values; flip 🔧 → ✅ after verification.

## Addendum: body pushing (user, 2026-12-22) — SUPERSEDES the "Pushbox clamp" row (walk/run radial velocity = 0 at dist <= 0.90 m)

- Run stays disabled at close range: `dist <= RUN_STOP_DIST (1.2 m)` means P1 is in WALK_F, not RUN, so holding `f` pushes without sprinting.
- **Pushbox resolution along `r`:** `overlap = (r1 + r2) - dist` (0.45 m each, min_dist = 0.90 m). When `overlap > 0`, push both fighters apart along `r`. **Bias toward the defender** when one fighter is actively walking forward (WALK_F) and the other is stationary/neutral: ~75–85% of the shove to the defender, 15–25% to the walker (100% to the defender if the walker is "anchored/braced", subject to bounds).
- **Corner/wall:** if the pushed fighter hits the arena boundary, the remaining overlap goes back onto the pusher so nobody clips outside the stage.
- Open: exact bias value (default proposal 80/20), when both walk into each other (default 50/50), what "anchored/braced" means (not defined; ignore in Phase 1), whether the pushed fighter's state changes (default: no).
- Must stay symmetric by *role* (pusher/defender), never by player index, so P1/P2 mirror tests still hold. Implementation queued after the current input-bug investigation.
- **Confirmed values (user):** when WALK_F contacts the opponent's pushbox (`dist < 0.90 m`), resolve the overlap along `r` with shove bias **0.85 to the non-pushing fighter, 0.15 to the pusher**. **RUN is ineligible while in contact** (no sprint start/continue while overlapping/touching). Replaces the 80/20 proposal above.

## Addendum: KBD / backdash cancel terminology (user, 2026-12-22)
- **KBD (Korean Backdash)** = canceling BACKDASH recovery with `d/b` (crouch guard), then releasing to `b` to trigger another backdash. Standard notation: `b,b → d/b → b → d/b → b…`; **simplified KBD (our spec): `b,b → d/b → b,b → d/b`**. Faster spacing than raw `b,b`, and safer: the `d/b` gives low-guard / high-duck coverage between dashes.
- **Backdash Cancel (BDC)** = the general idea of canceling backdash recovery into any action (`d/b`, sidestep, stance).
- Character-specific variants (sway / QCB backdash, back-roll) are future per-character data, not in the universal template.
- Phase 2 build: 16-frame input ring buffer + data-driven per-state cancel table (see section 4). Blocking/hurtboxes stay later, so the guard coverage is only visible as the Crouch_Block state for now.

## Backlog: movement tech wishlist (user, 2026-12-22) — not in Phase 2 unless noted
| Tech | What it is | Status |
|---|---|---|
| KBD / simplified KBD | `b,b → d/b → b,b…`; cancel backdash recovery into low guard | Phase 2 (in progress) |
| Backdash cancel (BDC) | Cancel backdash recovery into any action (`d/b`, sidestep, stance) | Phase 2 (table rows) |
| SSL / SSR cancel | Cancel a whiffed/blocked poke or backdash into a lateral step (`u,u`/`d,d`), then into `b`/`d/b` | Phase 2 for movement states; pokes need attacks |
| Sidewalk loop (SWL/SWR) | Hold the 2nd vertical tap into a continuous orbit | ✅ built |
| Dash-guard / instant brake | `f,f → b` or `d/b` from frame 5+ | Phase 2 (table rows) |
| Run-stop / WR-cancel | Drop out of RUN at 1.2 m or via `b` into WALK_F/guard/running move | ✅ auto-exit; `b` cancel Phase 2; moves need attacks |
| Push-walk (body shove) | WALK_F in contact, RUN disabled, shove 85/15 | ✅ built |
| Instant-WS / crouch cancel | Use the 8f RISING as a bridge into a fast check or `f,f`/sidestep | sidestep ✅; `f,f` Phase 2; checks need attacks |
| Low-hop spacing | 26f low-arc `u/f`/`u/b` to clear lows | ✅ built (tune) |
| Fuzzy guard / crouch-guard flicks | Alternate `d/b` and `b` on a rhythm | needs blocking; Phase 3 |
| Micro-step / frame-trap step | Tiny 4–6f lateral/forward nudge, not a full 18f sidestep | backlog (new move, needs spec: input + distance) |
| Wavedash / crouch-dash cancel | Chained forward crouch-dash entries (`f,n,d,d/f` or `f,f` cancels) | backlog (needs input motion detection + spec) |
| Sway / QCB backdash | Character-specific back motion instead of `d/b` cancel | backlog (per-character data) |

**Engine requirements underneath all of these:** (1) data-driven `cancel_from_frame` per state instead of hard lockouts; (2) **input buffering across state exits** — a cancel input pressed in the last frames of a dash/backdash (or before the cancel frame) fires on the first eligible frame (`CANCEL_BUFFER_FRAMES`, default 6); (3) zero-inertia stops in NEUTRAL; (4) clean VERT_PENDING bypasses for `d/b` and active sideways orbits.
