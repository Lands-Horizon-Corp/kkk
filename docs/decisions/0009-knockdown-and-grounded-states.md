# 0009. Knockdown loop and grounded states

- **Status:** accepted; item 1 ("no input is read" in the grounded states) is superseded by ADR 0010 / 0012
- **Date:** 2026-12-22

## Context

The user wants Tekken-style okizeme. Build step 1 of [grounded.md](../systems/grounded.md): one guaranteed trigger (the Absolute) that exercises hit, air arc, floor bounce, lying on the ground, rise. Wakeup movement, rolls, tech rolls and wakeup attacks come in later passes and must be able to hook into the same states. A debug harness (keys 1/2/3) must let the user lie on the ground for a long time without landing the Absolute every time. Constraints: ADR 0005 (fixed point, hashed 4-byte fields, no padding), ADR 0006 (volumes and levels), ADR 0007 (every state = one `STATE_TABLE` row, only `enter_state` assigns `.state`).

## Decision

1. **Seven new `Fighter_State` values (appended):** `Air_Hit`, `Kd_Bounce`, `FUFA`, `FDFT`, `FUFT`, `FDFA`, `Wake_Stand`. All are lockouts with only an `update` (plus `motion` for `Air_Hit`): no cancel row, no ground rule, no interrupt row, no input is read.
2. **Trigger = data.** `Attack_Row` gains `knockdown: bool` and `orient: Fighter_State` (one of the four grounded states, relative to the attacker, never random). Only row 4 (Absolute) sets them, `orient = FUFT`. `resolve_combat` pass B: blocked -> block stun (the Absolute cannot be blocked); defender already in the loop -> recorded HIT, no reaction (lockout, no juggle, no re-knockdown); `knockdown` row -> `knock_down`; else the old rules.
3. **Loop timing:** `Air_Hit` (arc with `AIR_HIT_VY` = 11 g, knockback `AIR_HIT_KNOCK_SPEED` through `jump_d`, until `y <= 0`; 23 f from the floor) -> `Kd_Bounce` (`KD_BOUNCE_FRAMES` 7) -> grounded orientation (`kd_stay` frames) -> `Wake_Stand` (16 f) -> Neutral (the ground rules run the same step).
4. **Two new hashed fields (4 bytes each):** `kd_orient` (the grounded state to settle into; lives through the whole loop, 0 outside) and `kd_stay` (grounded duration: `GROUNDED_MAX_FRAMES` 60 for a real hit, `KD_STAY_DEBUG_FRAMES` 600 from `force_knockdown`; 0 outside). `Fighter` 156 -> 164 B, `Game_State` 320 -> 336 B. `sanitize_knockdown` clamps both.
5. **Hurt volume by geometry:** `hurt_volume` returns 0.3 m (`HURT_GROUND_H`) for the grounded states and `Kd_Bounce`, so the existing bands decide: High (1.20+) and Mid (0.60+) whiff, Low (0-0.05) and Absolute hit. `Air_Hit` and `Wake_Stand` use the standing cylinder (lifted by `y` while airborne).
6. **Facing is locked** for the whole loop (impact facing, re-aimed at the attacker at impact), so FT / FA is relative to the attacker.
7. **Pushbox:** grounded fighters keep the full pushbox and the arena clamp; the existing symmetric `separate` / 85-15 body push applies unchanged (nothing teleports, 0.90 m minimum holds).
8. **Debug harness, not an input:** `force_knockdown(gs, idx, orientation)` (puts the fighter into `Air_Hit` as if hit, with the long stay) and `reset_match(gs)` (= `init`). Never recorded in an input stream.
9. **Orientation geometry:** key 2 (fall forward) = `FDFA` (face down, head toward the opponent), key 3 (fall backward) = `FUFT` (face up, feet toward the opponent). The spec's wording for FDFT / FDFA is ambiguous (a "standard front flop" with "feet toward" cannot have the head toward the opponent); the user's key description fixes `FDFA` as the forward flop. `FDFT` is then the face-down fall with the head away.

## Consequences

- The three golden hashes change twice-over only by layout (new fields, always 0 in those scripts); behaviour is field-for-field identical (proof in the journal). Existing tests that used the Absolute as a generic "hit" were edited (journal lists them).
- Later passes add wakeup states by adding `control` rows to the grounded / `Wake_Stand` handlers; `kd_stay` already lets the grounded states be arbitrarily long for testing.
- Tech rolls hook into `Kd_Bounce`, which is exactly the tech window (no input is read there yet).
- Rejected: separate `Knockdown` flag field (the state itself is the flag), random orientation (determinism and design), a pushbox-less grounded body (would let walkers stand inside a downed fighter).

## Update (docs pass 2026-12-23)

The grounded states now have a `control` handler (`grounded_control`, `WAKE_RULES`) and the chain is `Kd_Bounce` -> (tech roll / quickstand) or grounded -> getting up; see [movement.md](../systems/movement.md) section 20. The constants and fields of this ADR are unchanged.
