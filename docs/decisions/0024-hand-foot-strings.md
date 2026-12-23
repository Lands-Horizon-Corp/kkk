# 0024. Hand and foot strings (Phase 3): branch list, specificity, priority

- **Status:** accepted
- **Date:** 2026-12-23

## Context

Phases 1 and 2 (ADR 0019, 0023) gave every starter at most one follow-up (`link_to`). Phase 3 needs mixed-limb strings (`1,3`, `2,4`, `3,1`), three-hit chains (`1,2,3`, `3,1,4`), a starter with two competing follow-ups (`1,3` against `1,d+3`) and the stress chains `1,3,2,1` and `1,3,2,1,4`.

## Decision

1. **A fixed branch list per row.** The old fields `link_to` / `cancel_from_frame` / `cancel_until_frame` stay as the primary branch (neutral, priority 0) so the Phase 1 / 2 rows and tests are untouched. `Move_Def.extra: [2]Branch` adds up to two more, so `MAX_BRANCHES` = 3. `Branch` = `{to, dir, from, until, prio}`. POD, fixed size, no heap, contextless. Helpers: `row_branch`, `row_links_to`, `link_parent`, `pick_branch`, `branch_gap`.
2. **Resolution (`pick_branch`).** Inside a branch window the newest unconsumed press edge of the branch button in the 4 f attack buffer is read together with the direction held on that frame. A neutral branch accepts any direction; a directed branch needs it. Score = specificity (directed +1000) minus priority x 10 minus slot, highest wins. So `1,d+3` beats `1,3` when `d` is held on the press frame, `1,3` wins otherwise, and a tie between equal branches goes to the lower `prio`, then to the lower slot. Link rows can carry their own branches (`1,3` -> `1,3,4` or `1,3,2`).
3. **Fires once.** The chosen press is consumed by `start_attack` (`cancel_mark`), exactly as in Phase 1: a buffered press never fires twice, a held button never re-fires, and link rows are never started from a neutral press (only through their parent).
4. **Delay / fuzzy-guard windows are data.** `branch_gap(parent, link, n, kind)` = `n + link.startup - (parent.startup + stun + 1)` for press frame `n`: `<= 0` means the follow-up lands while the defender is still locked (true string); `> 0` is that many free frames (fuzzy guard / delay). Invariant, tested for every branch: on HIT the gap is `<= 0` across the whole window (guaranteed); on BLOCK the gap is `<= 0` at the window start (true blockstring) and later presses may leave a gap. Windows of 15 -> 44 and 18 -> 45 were shortened to keep the hit guarantee.
5. **Fifteen rows appended (ids 33..47, all `String_Link`).** Source tags:
   - `Jin_TK8` (startup and advantages equal the reference; link startup, active, recovery ours): `1,3`, `1,3,4`, `2,4`, `2,1,4`, `d/f+1,4`, `d/b+2,3`, `3,1`, `3,1,4`.
   - `Placeholder`: `1,d+3` (no reference row), `1,3,2`, `1,3,2,1`, `1,3,2,1,4` (stress chains), `1,2,3`, `1,2,4`, `d/b+2,2,3`.
6. **Deviations from the reference.** `1,2,3`, `1,2,4`, `d/b+2,2,3`: our hit advantage (+8 / +6 / +8) is a stand-in, the reference hits are launches or knockdowns (Phase 10). `d/b+2,3` airborne state (+7a) is not modelled. Counter-hit launches of `1,3,4`, `2,1,4`, `d/f+1,4`, `3,1,4` are the `Launches_On_CH` flag only. Branch windows are ours.
7. **Render side.** `src/anim`: String_Link rows snap their strike earlier (`clamp(startup/2, 2, 6)` instead of `startup/4`) so the link does not lag behind the hit volume; a Low link row from a standing starter takes the crouch pose (`attack_duck` = 1 for `Low`), which also fixes the IK reach of `1,3` and `3,1,4`. This removes most of the `d+3,3` kneel-to-kick pop (support knee 0.22 -> 0.18 rad per tick, striking foot 0.53 -> 0.30 m per tick, no other joint over 0.12 m). The Blender is unchanged (setting the link blend to 0 breaks the combo continuity tests). The pelvis rise between the kneel and the kick is inherent to the move.
8. **Tests.** Category `p3` (25 tests, `tests/sim/sim_suite_p3_test.odin`). Edited existing tests (assertions unchanged in spirit): the pinned-rows list in `p0` extended with 33..47; `p1` link-has-no-link rule relaxed to "or a Phase 3 row"; `trans2` builds whole chains, iterates all branches, expects 22 links. Two anim tests (link strike continuity, kneeling-leg ease). `tools/framedata` and `tools/transitions` press whole chains; both clean.

## Consequences

- **Golden hashes: no change.** `GOLDEN_HASH_900`, `GOLDEN_KBD_HASH` and `GOLDEN_COMBAT_HASH` pass with no edit. None of the three scripts reaches a new row (new rows are only entered through a parent link with a second matching press) and the primary branch scores the same as before, so there is no divergence to dump.
- `Move_Def` grows by the `extra` array; `Fighter` is unchanged (164 B).
- Not built: Phase 4 chords, WS strings (Phase 6), launch / knockdown outcomes of the 3-hit finishers (Phase 10), the remaining `phase_guess` 3 reference rows (`f+3,1`, `d/f+2,4`, `b+3,2`, the 10-hit string).
