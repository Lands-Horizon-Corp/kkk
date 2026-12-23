# 0014. Back-turned stance, landing, full crouch + rise window, wall slide, sidewalk ease-out, crouch-dash chain

- **Status:** accepted
- **Date:** 2026-12-23

## Context

The queued non-attack movement pass (items 1-6 of the former movement-next spec, now [movement.md](../systems/movement.md) section 23: user decisions 2026-12-23, plus review notes and the sidewalk ease-out request). Rules as built: [movement.md](../systems/movement.md) section 22. Reverses part of ADR 0011 ("no hits-from-behind rules yet").

## Decision

1. **Back-turned stance.** Five states appended to `Fighter_State`: `Bt_Neutral`, `Bt_Walk_Away`, `Bt_Turn`, `Bt_Crouch`, `Landing`. `bt_gate` (last stage of `update_fighter`) moves Neutral / Walk_B / Guard to `Bt_Neutral` and Crouch / Crouch_Block to `Bt_Crouch` when `dot(face, toward) < BT_ENTER_DOT` (cos 122 deg, strict) and back when `dot > BT_EXIT_DOT` (cos 118 deg, strict); exits never snap `face`. A back-turned fighter is in no guard state, so every blockable level hits it (Absolute unchanged). In the stance f / b are relative to the facing: `b` = `Bt_Turn` (11 f, 18 deg per frame, last frame picks Guard / Crouch_Block / Crouch / Walk_F / Neutral from the held keys through `recover_held` and then sets the exact facing), `f` = `Bt_Walk_Away`, `d` = `Bt_Crouch`, `u,u` / `d,d` = Sidestep (orbit tangent). A back-turned Sidestep / Sidewalk keeps the facing (`realign_facing` snaps only while `dot > BT_EXIT_DOT`). Zero direction or zero face: nothing is judged.
2. **Landing.** `jump_update` enters `Landing` (4 f) on every touchdown; `landing_update` ends with the shared recovery helper (`recover_free`, ADR 0015).
3. **Full crouch and the rise window.** The crouch-posture frame counter lives in the existing hashed `Fighter.hold_age` (posture states Crouch, Crouch_Block, Crouch_Walk, Crouch_Dash, Bt_Crouch; `transition` starts it at 1, carries it across posture changes and zeroes it when the posture ends; `second_press_held` counts it; `sanitize` restarts a hostile 0). `is_full_crouch` = 11+ frames. `crouch_control`: release with `b` held = Guard, full = `Rising` (`WS_WINDOW_FRAMES` 7, replaces the 8 f `RISING_FRAMES`), partial = Neutral + ground rules the same step. New cancel rows from Rising: `d/b` Crouch_Block, `b` Guard (`Back_Hold`: held two frames so `b,b` still backdashes), `d` Crouch.
4. **Wall slide.** `wall_slide` (Sidestep / Sidewalk only): remove the outward normal component, re-clamp onto `ARENA_RADIUS`, then the existing pushbox + `WALL_ITERS` solver.
5. **Crouch-dash chain.** Six cancel rows from `Crouch_Dash` frame 6 (motion, f,f, u,u, d,d, d/b, b, in that priority). The motion row uses `crouch_dash_input_at(.., need_live)` with the 6 f cancel buffer and the usual `consume_inputs`. `try_cancel` no longer zeroes `hold_age` when the source is a crouch posture state (posture -> posture cancels keep the counter).
6. **Sidewalk ease-out.** Releasing a held Sidewalk ramps the orbit speed to zero over `SIDEWALK_EASE_FRAMES` (6); `hold_age` counts the ease frames in Sidewalk (0 = held; `enter_sidewalk` clears the count the Sidestep leaves behind); any other input leaves it on the same step; the double-tap Sidestep is unchanged.
7. No layout change: `Fighter` 164 B, `Game_State` 336 B, no new hashed field.

## Consequences

- **Golden hashes changed** (all three): `GOLDEN_HASH_900` 0xe44850d696a04c1d -> 0xa63d89b1e7e53c36, `GOLDEN_COMBAT_HASH` 0xf4c310e980b95c36 -> 0xad52c211375a9899, `GOLDEN_KBD_HASH` 0xbc59aded461c65df -> 0x6626591fe40ec77. Proof (a temporary trace test dumping every Fighter field per frame of the three scripts, `hold_age` zeroed in the posture / Sidewalk states, run on a copy of the pre-pass tree and on copies of this tree with features ablated): all six features ablated = byte-identical for all three scripts (900 + KBD + 900 frames); each feature on alone: back-turned, wall slide, chain: no divergence; landing first diverges at frame 149 (g900) / 42 (combat); rise window 110 / 31; ease 70 / 494; the KBD script never diverges, its hash differs only through the new meaning of `hold_age` in crouch states.
- Existing tests edited with reasons: cancel-row harness (`Crouch_Motion`, `Back_Hold` rows), `test_jump` / `test_state_one_step...` (landing state), hop-cycle tests (29 -> 33 f), `test_air_facing_lock` (the fighter is back-turned after the jump, `b` turns it), `test_crouch_block_and_pending` (d/b -> b = Guard at once), `test_happy_crouch_release_ff` (a full crouch is needed for the window), sidewalk tests (ease), smoke reachability scripts, state-table sets, the determinism script's `seen` set (Rising is no longer reached by short random crouches, Landing is).
- Behaviour changes to confirm: movement.md 22.7.
- Not built: attacks out of the back-turned states, the transition audit (done by [ADR 0015](0015-smooth-transitions.md)).
