# System: Facing and realignment (Tekken-style, no auto-tracking while idle)

**Status: BUILT (2026-12-23, ADR [0011](../decisions/0011-facing-and-realignment.md)), with one correction by the user: the fighter who MOVES sideways (Sidestep / Sidewalk) always keeps facing the opponent; only the OTHER, idle fighter stays put.** Before ADR 0011 the sim re-pointed every free fighter at the opponent every step, so a sidestepping P1 spun P2 with it and nobody could reach a side or back; this page records the replacement rule. Frames are 60 Hz.

## 1. Rule

Each fighter has its own `face` (unit vector, already hashed). It is updated to point at the opponent ONLY when the fighter does one of these actions; otherwise it is kept.

### 1.1 Realign (face := toward the opponent)

| Action | When | Notes |
| --- | --- | --- |
| `Walk_F` | every step while walking forward | forward input moves along the radial axis toward the opponent as today, and the facing snaps to the opponent |
| `Dash_F`, `Run` | every step | same |
| `Crouch_Walk`, `Crouch_Dash` (ADR 0012) | every step | forward-moving crouch states: the mover keeps facing the opponent, like Walk_F |
| `Sidestep`, `Sidewalk` | every step (the mover tracks the opponent while it orbits, as in Tekken) | the orbiting fighter never turns its back; the idle opponent does not follow it |
| Start of an attack (`Attack` entered) | once, on the step the attack starts (startup), not continuously and never after the active frames start | the existing "facing locked at the start of an attack" stays: the attack volume uses the face fixed at that moment |
| (optional, later) Walk_B / stepping back into alignment | not now | would be a tunable turn rate; out of scope |

### 1.2 Keep facing (no auto-rotation)

| State | Rule |
| --- | --- |
| `Neutral` (idle) | keeps its previous facing while the opponent orbits; this is what lets a sidewalking player reach the side or back |
| `Walk_B`, `Guard`, `Crouch` (plain), `Crouch_Block`, `Rising`, `Pre_Jump`, every roll / tech roll / wake state | keep facing (no snap) |
| ~~`Sidestep`, `Sidewalk`~~ | moved to the realign list above (user correction 2026-12-23) |
| `Backdash` | keeps facing (committed move) |
| `Jump` | facing locked while airborne (as today) |
| `Hit_Stun`, `Block_Stun` | keep facing (no instant 180 turn because the opponent crossed an angle) |
| Knockdown family (`AIR_HIT`, `KD_BOUNCE`, grounded, `WAKE_STAND`) | keep facing (the lying pose uses it) |

Decision (user, 2026-12-22): **realignment is an instant snap** on those actions (no turn rate in this pass). ~~Decision: no hits-from-behind rules yet.~~ **REVERSED by ADR 0014 (2026-12-23, user):** a fighter whose stored facing is more than 120 degrees from the opponent (`dot(face, toward) < cos 122`, leaves at `cos 118`) is back-turned (`Bt_Neutral` / `Bt_Walk_Away` / `Bt_Turn` / `Bt_Crouch`, movement.md 22.1) and cannot Guard or Crouch_Block; blocking, hit levels and evasion otherwise stay as built. Leaving the stance never snaps `face`; `Bt_Turn` rotates it 18 deg / frame to the opponent. A back-turned Sidestep / Sidewalk keeps the facing until the opponent is back inside 118 deg (then the mover snap of 1.1 applies).

## 2. What must not change

1. **Radial / tangent axes are defined by the line between the fighters**, not by facing. `f` / `b` still mean toward / away from the opponent, `u` / `d` still mean the +z / -z tangent (the sidestep orbit centre is the opponent). So pressing forward while the fighter faces elsewhere moves it TOWARD the opponent and snaps its facing to the opponent (that is the "realign as they move" behaviour).
2. Attack geometry uses the ATTACKER's facing at the start of the attack (snapped to the opponent at that moment). A fighter that has not realigned can still be hit: the hurt volume is a cylinder, facing does not matter for it.
3. The rig draws the figure along `face`, so an unrealigned fighter visibly looks away; the pose code must not assume the figure faces the opponent (`anim` uses `face`, not the opponent position; verify its tests and the strike tests, which use a fighter facing the target).
4. Sidestep / sidewalk orbit maths (distance to the opponent stays constant) must not change and must not depend on facing.
5. Mirror symmetry (P1/P2), determinism and rollback tests stay green; golden hashes WILL change because facing now evolves differently (idle fighters keep an old `face`): explain it and prove movement distances and states are unchanged where facing is irrelevant.

## 3. Points settled while building

Initial facing at match start and after `reset_match` / `force_knockdown`: each fighter faces the opponent (`update_facing`, used by `init` and tests only). `Pre_Jump` -> `Jump` keeps the takeoff facing; `u/f`, `u/b` jump directions are relative to the opponent line. Stun pushback runs along the line between the fighters, not along facing. Body push, wall and the 0.90 m minimum distance are unaffected. The F1 overlay does not show the facing angle (backlog). The tests (category `face`, 9 tests) and the build order of the original plan are done; see section 6. Behind-the-back rules are built: [movement.md](movement.md) section 22.1 (the back-turned stance reverses the "no hits-from-behind rules yet" decision above).

## 6. As built (ADR 0011)

`realign_facing` (`src/sim/push.odin`, end of `step`) snaps `face` for a fighter that ends the step in `Walk_F`, `Crouch_Walk`, `Crouch_Dash` (ADR 0012), `Dash_F`, `Run`, `Sidestep` or `Sidewalk`, and re-aims a non-unit (hostile / zero) `face`; `starts_attack` (`push.odin`, called from `step` right after `update_fighter`) snaps once when an `Attack` or a wake attack was entered this step, using the start-of-step opponent position, and the move keeps it. `update_facing` (aim both) stays for `init` / tests. Motion hooks take the radial axis `toward` (not `face`), so walk, dash, backdash, rolls and the jump takeoff are unchanged. The camera follows the line between the fighters (it used `P1.face` before). Tests: `make test-cat CAT=face` (`tests/sim/sim_suite_face_test.odin`). Interaction with the wakeup pass: rolls, tech rolls and `Wake_Backdash` are face-free (they move along the radial axis / orbit), the lying pose and wake attacks use the stale locked facing (a fighter knocked down keeps the impact facing; a wake attack snaps once at its start); the rig draws along `face`, so a fighter that has not realigned visibly looks away.
