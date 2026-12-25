# 0035. Pushback feel: eased slide, shared block pushback, wall remainder

- **Status:** accepted (feel questions open, see "Open")
- **Date:** 2026-12-25

## Context

Play-test: "when I hit them they stop", "when they block they are still", "when I hit I move forward". Probe before the change: a jab at 0.9 m moved the defender 0.15 m in 3 frames (0.05 m per frame, constant) on hit and on block, then it stood dead still for the rest of the 26 / 19 frame stun; the attacker never moved. Roadmap goal: Tekken 8 feel, controls and feel are the top quality bar. ADR 0006 defined the old rule (radial, constant speed, defender only).

## Plan (phase workflow)

- **Goal:** a clear, eased slide back on hit AND block; on block the slide is shared between defender and attacker so spacing does not collapse; at a wall the attacker takes part of what the wall stopped. Out of scope: hitstop (not built), wall splat / wall carry (Phase 10), a forward step of string links (see Open).
- **Reuse:** `enter_stun` (already carries the push), `pushback_step` (already called from `step`), `Fighter.push_left` (no new field), `resolve_bodies` (the pushbox and wall solver, untouched), the render shuffle of ADR 0032 (`Attack` and `Block_Stun` are shuffle states already).
- **Data first:** `Move_Def.push_pct` (u16, total slide in percent of `pushback`, 0 = class default) and `Move_Def.block_split` (u8, percent of the total the defender takes on block, 0 = 60). `pushback` keeps its meaning (the base) so every table, test and reference stays valid. No per-move branch in code.
- **Rules to prove (tests `test_pb_*`):** hit slide = data and the attacker does not move; ease-out shape (no step above `PUSH_MAX`, never faster than the step before, no gap inside the slide); the slide ends inside the stun; block shares add up to the total; the attacker slides back; corner: the defender stays in the arena, the attacker takes part of the remainder, gap growth bounded by the total, no pushbox overlap; P1 / P2 mirror; frame advantage and stun lengths equal the data; whiff and trade; poison (hostile `push_left`); zero rows; rollback in the middle of a slide; chaos invariants; total per row bounded.
- **Risks:** golden hashes move by design (proof below); string rows must keep connecting; the i10 punish floors and the xphase sequences were the tests that found the real constraints.

## Decision

1. **Profile (fixed point, no floats).** Per step the slide moves `ceil(left / PUSH_DIV)` clamped to `PUSH_MIN .. PUSH_MAX`: `PUSH_DIV` 3, `PUSH_MAX` 0.08 m (4.8 m/s), `PUSH_MIN` 0.008 m. Steps never grow and never stop in the middle; a 0.15 m jab slide takes 8 frames (was 3), 0.6 m takes about 15, always inside the stun (tested). `push_left` still holds what is left, so rollback needs nothing new.
2. **Total.** `push_total(row)` = `pushback * push_pct / 100`, `push_pct` 0 = `PUSH_PCT_DEFAULT` 150 for a single, `PUSH_PCT_STRING` 100 for a row that is part of a string (a `String_Link` row, or a row with `link_to` / extra branches), capped at 1 m. A hit gives the defender all of it.
3. **Block share.** The defender takes `block_split` % (default 60), the attacker the rest (default 40). The attacker slides while it is in its move (`Attack` state or a wake attack): pass C of `resolve_combat` adds its share after the defender reactions, so a same-step trade keeps each fighter's own stun slide. The slide is dropped the moment the attacker leaves the move (`pushback_step` zeroes it in every other state), so it never carries into a walk or a jump.
4. **Wall remainder.** In `step`, after `resolve_bodies`, a stunned defender that moved less than it was asked to hands `WALL_SHARE_PCT` (50) % of the shortfall to the opponent's `push_left` (if it is in its move). The pushbox solver is unchanged, so overlap and arena bounds hold as before.
5. **Switch.** `PUSHBACK_FEEL :: #config(PUSHBACK_FEEL, true)`; false restores the old constant 0.05 m / frame defender-only slide bit for bit.
6. **Layout.** No `Fighter` field added (`Fighter` 292 B, `Game_State` 592 B unchanged), so sanitize and the size assertions stand; `push_left` is clamped to `0 .. 1 m` as before.

## Why these numbers (found by running the suite, not guessed)

- `150 %` for singles, but strings 100 %: at 150 / 200 % on every row the 5-hit chain `1,3,2,1,4`, `1,3,2` and `2,1,4` stopped connecting (cumulative slide beyond the 1.75 m max range of a jab: there is no forward step in a string yet) and the i10 punish floor failed for `2,1,4` and `d/b+2,2` on block. At 100 % strings are exactly as long as before, only slower.
- Wall share 50 %: at 100 % `2,1,4` blocked at the wall pushed the attacker 0.65 m, beyond the i10 jab (frames say punish, geometry says whiff: `test_p5_happy_the_i10_and_i15_punish_floors...`). At 50 % every floor holds.
- Per move class (m, total slide): jab 0.15 (string row), `2` / `3` 0.20, `d/f+1` / `f+3` 0.25 / 0.30 (single x1.5: 0.375 / 0.45 only where not a string row), `f+4` 0.60, `3+4` / `d+3+4` 0.45; block: defender 60 %, attacker 40 %. Exact per-row values are printed by `test_pb_happy_print_the_slide_numbers_per_move_class`.

## Golden proof

Per-tick dumps (state, atk, state_frame, pos, push_left, stun_len, has_hit, out_kind of both fighters) with the switch on vs off:

| Script | First differing tick | What it is | Lines identical before |
| --- | --- | --- | --- |
| `GOLDEN_HASH_900` | 182 | first slide step after the first hit (tick 181, P2 jab); no stun before | 365 of 1800 |
| `GOLDEN_COMBAT_HASH` | 330 | P1 is hit by `3+4` (row 52): stun entered with 0.45 m instead of 0.30 m; no stun before | 659 of 1800 |
| `GOLDEN_KBD_HASH` | none | no attack bits | all |
| realloop `p1_offence` | 1103 | block of row 13 (attacker share set) | 2206 of 9600 |
| `p2_offence` | 2346 | first slide step after the hit on 2345 | 4692 |
| `mixed_session` | 768 | first slide step after the hit on 767 | 1536 |
| `control_feel` | 252 | jab blocked | 504 |
| `tour`, `stance_attacks` | none | no hit or block | all |

With `-define:PUSHBACK_FEEL=false` the whole sim suite (734 tests) passes with the OLD goldens and the six realloop hashes return exactly (each golden is a `when PUSHBACK_FEEL` pair, the old value kept as `*_NOPB`). New values: `GOLDEN_HASH_900` 0xbc28ffc32d3cb865, `GOLDEN_COMBAT_HASH` 0xe058ddb2ecbf1336, realloop in `tests/replay/realloop_test.odin`.

## Consequences

- Frame data unchanged (startup / active / recovery / stun, advantage): `make framedata` 0 new deviations; `test_pb_sync_frame_advantage_and_stun_lengths_are_the_data_with_the_slide`.
- Tests that asserted the old exact distance now compare to `push_defender` (block, p1, wake); the xphase driver walks back in between moves (a blocked move now slides the attacker back, as a player would).
- New category `pb` (19 tests), shots presets `pb_jab_hit`, `pb_jab_block`, `pb_f4_block`, `pb_corner_block` and `--corner` (P2 against the +x wall).
- Render: no change needed (`Attack` and `Block_Stun` are shuffle states, the Hit_Stun ease of ADR 0032 reads the same); `make smooth` is part of the gate.

## Open

- A jab hit still slides only 0.15 m, because strings have no forward step. Raising string rows needs an attacker step-in on `link_to` (Phase 7 strings); then `PUSH_PCT_STRING` can go to 150 to 200.
- Wall share 50 % is a compromise with the punish floors, not a Tekken number.
- Attacker slide stops at the end of its move (a long recovery keeps it, a short one cuts the tail).
- Hitstop (not built) will make hits feel heavier than distance alone.
