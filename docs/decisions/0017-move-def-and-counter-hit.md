# 0017. Move_Def data layer, frame advantage and counter-hit (roadmap Phase 0)

- **Status:** accepted
- **Date:** 2026-12-23

## Context

[roadmap.md](../roadmap.md) Phase 0 asks for a `Move_Def` table, frame advantage from the data, a counter-hit flag and hitstun / blockstun that leave through the shared recovery helper. The user fixed the defaults: the game stays health-free (ADR 0006 amendment), the four hit levels stay, the buffers stay at 4 / 6 / 16 frames, and the movement (47 states) must not change.

## Decision

1. **`Move_Def`** replaces `Attack_Row` (kept as an alias, so `attack_row`, `ATTACKS`, the anim package and the old tests read unchanged). New fields: `id`, `damage`, `chip_on_block`, `hitstop` (all data only, 0, never applied), `ch_hitstun` (0 = same as `hitstun`), `cancel_from_frame` (0, not wired), `flags: Move_Flags` (`Homing`, `High_Crush`, `Low_Crush`, `Armor`, declared and unread). The roadmap's `hit_level` is the existing field `level` (renaming it would touch anim and the tests for nothing). Every old number is unchanged.
2. **`frame_advantage(move, kind, counter)`** = `(stun - 1) - (active + recovery)`, a pure function of the data. `hit_stun_length(move, counter)` is the one place that picks `ch_hitstun` over `hitstun`. `tools/framedata` prints section 10.6 with the formula and the value measured by stepping the real sim, and fails (`FAIL`, `make framedata` aborts) when they differ.
3. **Counter-hit** = a Hit (not a Block) that lands while the defender is in the startup of its own attack (`state_frame + 1 < startup`). Decided in the first pass of `resolve_combat` (same snapshot as the hit itself), so a same-frame trade is not a counter-hit and stays symmetric. Stored in `Fighter.block_stance` of the defender's `Hit_Stun` as `STANCE_COUNTER_HIT` (2); the field was only used by `Block_Stun`, so **no new field and no layout change** (`Fighter` stays 164 B, `Game_State` 336 B, all `#assert`s unchanged). `sanitize_combat` clamps it to 0..2 in Hit_Stun, 0..1 in Block_Stun, and zeroes it outside a stun; the stun exit hook clears it.
4. **Stun exit goes through `recover_free`** (amended 2026-12-23, user: "finish phase 0"; first built as the off switch `STUN_RECOVER_FREE`, now removed). `stun_update` calls `recover_free(f, c, false)`: a held `b` after the stun is `Guard` (8 f lockout) instead of `Walk_B`, `d/b` `Crouch_Block`, `d` `Crouch`, `f` `Walk_F` (Neutral + ground rules the same step), nothing held Neutral. The old exit already had zero dead frames; this one keeps that and makes a stun end like every other timed state. No other movement behaviour changes.
5. **Tests:** category `p0` (30 tests, 35 after the stun-exit amendment) and `tests/sim/script_helper.odin`, which drives the sim from `.kkkrec` notation scripts through `game:replay`.

## Consequences

- Golden hashes from the data layer alone are UNCHANGED (`GOLDEN_HASH_900`, `GOLDEN_KBD_HASH`, `GOLDEN_COMBAT_HASH`): no layout change, and the three scripts never give a row a nonzero `ch_hitstun`; the counter-hit mark only sets a field that is 0 whenever no hit lands in startup, and the flagged value changes nothing downstream because every `ch_hitstun` is 0. The three golden tests pass unmodified with CH live.
- Giving a row a real `ch_hitstun` is a data edit; it changes the stun length of counter-hits only (re-prove the goldens if a golden script contains one).
- Hitstop, cancels (`cancel_from_frame`), tracking and crush flags are declared or absent and wired in later phases.
- `check_invariants` (tests) now allows `block_stance` 2 in Hit_Stun.

## Amendment 2026-12-23: stun exit enabled, golden proof

- `GOLDEN_HASH_900` 0x2fc70488ac676a43 -> **0x770c841c5b4b4397**. Per-frame dump of every Fighter field of both fighters, all 900 frames, old exit (flag off) vs new exit (flag on), same tree: frames 0..204 identical; first difference at step 205 (frame counter 206): P2 leaves a Hit_Stun with `b` held, old `Walk_B`, new `Guard`. 695 of 900 frames differ after that (the paths diverge); the old exit reproduces the old golden (that is the hash the test held before this change).
- `GOLDEN_COMBAT_HASH` (0xa35a5d944d497e4f) and `GOLDEN_KBD_HASH` (0x6626591fe40ec77): per-frame dumps identical for all 900 / 70 frames, hashes unchanged (no stun ends with a direction held in those scripts).
- Tests edited: `test_block_stun_frames_and_no_chip` (after blockstun with `b`: `Guard`, was `Walk_B`; the d/b case is unchanged), `test_determinism_and_golden` and `test_smoke_golden_hash_900` (the new golden). 5 new tests `test_p0_*` for the stun exit.
- `make transitions`: no DEAD FRAME / FLICKER / STUCK / ASYMMETRY / RECIPE flag; Hit_Stun and Block_Stun keep zero dead frames.
