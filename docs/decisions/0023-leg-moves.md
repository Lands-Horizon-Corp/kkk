# 0023. Leg moves (Phase 2): kicks, homing and crush data, forced crouch

- **Status:** accepted
- **Date:** 2026-12-23

## Context

Phase 1 (ADR 0019) made the move table the command table for buttons `1` and `2`. Phase 2 adds the legs, buttons `3` and `4`, with the Jin TK8 archetype defaults (`assets/moves/reference/jin_tk8.json`). The graybox rows 3 (Low) and 4 (Absolute) were placeholders that the combat, knockdown and wake tests used as their Low and Absolute attackers.

## Decision

1. **Same mechanism as Phase 1.** Rows are appended to `ATTACKS` (ids 20..32); rows 3 and 4 become the real `3` (i14, High) and `4` (i13, High, Homing). Directions pick rows by `move_for_command`. Strings use `link_to` / `String_Link` (`d+3,3`, `d/f+3,3`, `f+3~3`).
2. **Numbers from the reference where a row exists, `Placeholder` otherwise** (`b+4` hit +5, `d+3,3`, `d/f+3,3`, crush windows). `blockstun` / `hitstun` are derived from the target advantages with `stun = adv + 1 + active + recovery`.
3. **Homing is data plus one hook.** `Move_Def.track_left` / `track_right` (frames, 0 = none): while the defender stands to that side of the locked facing and the frame is within the window, the hit volume centre follows the defender (`tracked_centre`). `4` tracks only the attacker's left (15 f). Attack facing is locked at press, so no sidestep can leave a 13 f startup volume in the current sim: tracking is proved by direct placement of the defender, not by a dodge.
4. **High crush is data.** `Move_Def.crush_from` / `crush_until`: inside the window the attacker's own hurt cylinder uses the crouch height (`in_high_crush`, folded into `is_crouched`), so High attacks whiff over `d+3` / `d+4`. Windows 4..18 / 4..19 are placeholders.
5. **Two new flags** (`Move_Flags` is `u8` and now exactly full): `Crumple_On_CH` (declared only, no `ch_hitstun` invented) and `Forced_Crouch` (the defender who is hit is left crouching).
6. **Forced crouch lives in the existing `block_stance` byte** (no new `Fighter` field, still 164 B): bit 1 = forced crouch, bit 2 = counter-hit mark (`STANCE_FORCED_CROUCH`, `STANCE_COUNTER_HIT`, max `STANCE_HIT_MAX = 3`). `is_counter_hit` tests bit 2. `d/f+3,3` second hit is a High, so it is ducked on hit (kept per the roadmap levels; tools show `n/a (ducked)`).
7. **Graybox Absolute kept** as row 20, `d/b+3` (source `Graybox`, knockdown, can_tech), so the ADR 0009 knockdown / tech / wake tests still prove knockdown. Tests use `ROW_ABS` (20), `ROW_LOW` (25 = `d/b+4`, preserves the old Low-vs-Sidestep matrix) and `ABS_PAD_P1`.
8. **Render side:** kick poses in `src/anim/states.odin` (`attack_spec` kick block, lunge from reach, chamber per level), a forced-crouch hit pose, and a tighter planted-foot threshold for kicks. 16 `p2_*` shots presets.
9. **Tests:** category `p2` (40 tests, `tests/sim/sim_suite_p2_test.odin`), 13 new `tests/combo` families, 10 presses and 3 links in the anim move test, 10 kick classes in `trans2` and in `make transitions`.

## Consequences

- **Golden hashes, per-frame proof** (old tree = HEAD 5c6b157 vs new, every field of both fighters): `GOLDEN_HASH_900` and `GOLDEN_KBD_HASH` identical (0 frames differ). `GOLDEN_COMBAT_HASH` 0xe9706f5d4a65bb71 -> 0x899389b7efefa058: identical through index 560, first difference at index 561 (P2 holds Right+B3 = `b+3` in Neutral; the old tree starts attack 3, the new one starts attack 26). An ablation with rows 3 and 4 restored to their old data and kicks ignoring direction is identical for all 1871 frames of the three scripts, so tracking, crush, forced crouch and the stance bits are inert there.
- Many existing tests that used row 3 / 4 as Low / Absolute were re-pointed to `ROW_LOW` / `ROW_ABS` (the assertions are unchanged).
- Deviations from the reference: `f+3` i14 (roadmap text said i12); `b+4` hit +5 (reference +15a launch is Phase 10); `f+4`, `b+3`, `b+4` have CH flags only; `f+3~3` is a 4 f link window with the reference `f+3,3` numbers; `d+3,3` and `d/f+3,3` have no reference row.
- Not built: WS+4 (Phase 6), CH launch / crumple outcomes, a sidestep that can actually dodge a homing move (needs attacks that do not lock facing), real crush relevance beyond High whiffs.
