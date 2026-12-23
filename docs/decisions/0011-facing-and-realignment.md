# 0011. Facing and realignment (no auto-tracking while idle)

- **Status:** accepted; the realign list was extended by ADR 0012 (`Crouch_Walk`, `Crouch_Dash`)
- **Date:** 2026-12-23

## Context

`update_facing` re-pointed every free fighter at the opponent every step, so when P1 orbited P2, P2 spun with P1 and nobody could reach the side or back. Spec: [facing.md](../systems/facing.md). Decisions by the user: realignment is an instant snap; no hits-from-behind rules yet; the fighter who MOVES sideways (Sidestep / Sidewalk) keeps facing the opponent (as in Tekken), the idle opponent does not turn.

## Decision

1. `realign_facing` (end of `step`) sets `face` toward the opponent only for a fighter that ends the step in `Walk_F`, `Dash_F`, `Run`, `Sidestep` or `Sidewalk`; a non-unit stored `face` is also re-aimed (hostile state). `starts_attack` snaps the facing once when an `Attack` or wake attack is entered (aimed at the start-of-step opponent position, the same value the old code had); the move keeps it. Every other state keeps its facing, including Jump, Backdash, Walk_B, Guard, crouches, stun, the knockdown / wakeup chain.
2. Radial and tangent axes come from the line between the fighters (`toward` in `Step_Ctx` and in the `motion` hooks, `along_dir`), so movement, orbit, dash, backdash, rolls and jump takeoff do not depend on `face`.
3. `update_facing` (aim both) remains for `init`, `reset_match` and test setup; `step` no longer calls it.
4. The camera follows the line between the fighters (it used `P1.face`).
5. No layout change (`face` was already hashed).

## Amendment (ADR 0012, 2026-12-23)

`Crouch_Walk` and `Crouch_Dash` are forward-moving states and join the realign list (`realign_facing` in `push.odin`): the fighter who moves forward crouched snaps to the opponent every step, like `Walk_F`. Nothing else of this ADR changes.

## Consequences

- **Golden hashes change** (`face` of idle fighters now evolves differently): `GOLDEN_HASH_900` 0x3e623f790af7bada -> 0xf38263daccc7c433, `GOLDEN_COMBAT_HASH` 0xa05c0f29626e73ec -> 0xfb19d89ac78af639; `GOLDEN_KBD_HASH` unchanged. Proof (differential run, previous tree vs this tree, 6000 scripts): while both fighters stay on the radial axis, states, positions, `y` and `face` are bit-identical for 3.57 M compared frames (random directions, buttons 1-3, up / down included until the first frame either leaves the axis). Off the axis, positions can differ by a few raw units after the first step following a locked state (Jump / Attack), because the old tree moved that step along the stale locked facing; the new tree uses the radial axis, which is the documented rule.
- Existing tests edited: `test_air_facing_lock`, `test_block_facing_locked_during_attack` (the premise "idle fighters track" is gone), the three golden constants.
- Behind-the-back hit rules stay backlog. A fighter that has not realigned is drawn looking away (the rig draws along `face`) and can still be hit (cylinder hurt volume).

## Amendment (ADR 0014, 2026-12-23)

The "no hits-from-behind rules" decision is reversed: a fighter whose facing is more than 120 degrees from the opponent is back-turned (4 new states) and cannot guard. A Sidestep / Sidewalk fighter that is back-turned (dot at or below `BT_EXIT_DOT`) keeps its facing instead of snapping every step; every other realign rule is unchanged.

## Update (docs pass 2026-12-23)

`realign_facing` also snaps for `Crouch_Walk` and `Crouch_Dash` (ADR 0012). Back-turned rules (the "no hits-from-behind rules" decision) were reversed by [ADR 0014](0014-back-turned-landing-rise-wall-slide.md) ([movement.md](../systems/movement.md) section 22.1).
