# 0018. Opposite cardinals resolve to Neutral at the input boundary (roadmap Decision 7)

- **Status:** accepted
- **Date:** 2026-12-23
- **Supersedes:** the raw-pad storage rule of [ADR 0016](0016-command-pattern-replay.md) (decision 2 and 5). 0016 is amended.

## Context

[roadmap.md](../roadmap.md) Decision 7 (locked by the user): `f+b` and `u+d` held together are Neutral on the latched input, applied before the 16-frame ring (and later the 48-tick ring). Before this change `step` only masked junk bits; `read_dirs` cancelled `L+R` / `U+D` for direction queries, but `input_hist`, `prev_input` and the press edges (`newly := inp - prev_inp`) saw the raw bits. So `L+R` held was not the same as neutral for edges (found while building the recorder, ADR 0016; an earlier attempt that canonicalized in `step` moved a golden hash and broke 6 tests, and was reverted).

## Decision

1. **`canonical_input(inp) -> Input`** (`src/sim/input.odin`, public, `proc "contextless"`): junk bits above `ALL_BUTTONS_MASK` dropped; `Left+Right` both set -> both cleared; `Up+Down` both set -> both cleared. Directions only: the buttons `B1..B4` are never touched, so the chords `1+2`, `3+4`, `1+3`, `2+4` pass through. Stateless (no last-wins / first-wins timestamps, no new `Fighter` field), idempotent, a pure function of the pad, so P1 / P2 mirror and rollback need nothing extra.
2. **Applied once, in `step`**, replacing the plain mask. Everything below it (`read_step_input`: the ring, `prev_input`, press edges, taps, buffered scans, cancel table) only ever sees the canonical pad. `read_dirs` keeps its own cancel (now a no-op on canonical input; it still protects hand-built states). `sanitize` still masks a hostile ring / `prev_input` to 8 bits; the next step overwrites the head slot with a canonical value.
3. **Rule that follows:** `f` held, `b` added, `b` released is the sequence `f, n, f`: a real double tap, exactly like the clean input. `f+b` held from neutral is nothing; releasing one side is a real edge of the other (`u+d` released to `u` is a real jump edge). The old "phantom edge" cases no longer exist.
4. **Replay.** `replay.normalize` is `sim.canonical_input`, so recordings store the canonical pad and never hold `L+R` / `U+D`; `format_input` never writes the `0xNN` hex form (every canonical pad has notation). **Format version 2** (`kkk-rec 2`). **Old files:** `kkk-rec 1` is **rejected** with the new `Parse_Error.Old_Version`, not migrated (a v1 recording was made against the old sim, which replays differently anyway: ADR 0016 already said a recording is valid only for the sim that made it). The loader leaves an empty recording. `parse_input` still accepts a hand-written `0xNN` and canonicalizes it, so a v2 file with one still plays as the sim would see it.

## Old tests changed (each reviewed)

| Test | Old assertion | Now | Why |
| --- | --- | --- | --- |
| `test_integ_snapshot_restore_and_ring_shadow` | ring slot == raw pad & mask | ring slot == `canonical_input(pad)` | The ring now holds the canonical pad by design. |
| `test_sad_socd_never_dashes` | no pattern with L+R / U+D ever dashes (incl. `b, L+R, b`) | patterns with no lone direction never dash; patterns with a lone direction (`b, L+R, b` = `b, n, b`) equal the hand-stripped clean pad frame for frame | `b, n, b` is a real Backdash; asserting "never" encoded the raw-bit behaviour. |
| `test_socd_no_phantom_edge` (renamed `test_socd_no_phantom_edge_dirty_chord_equals_clean_sequence`, moved to the `socd` file) | `f, f+b, f` is no dash; `d, d+u, d` no sidestep; `u+d` then `u` no jump | `f, f+b, f` equals clean `f, n, f`; `d, d+u, d` equals clean `d, n, d`; `u+d` held from neutral = Neutral, then `u` = Pre_Jump | f/b and u/d now cancel to neutral, so the release is a real press. |
| `test_crouch_sad_near_misses_do_not_dash` | case `f, n, d+u, d/f` (a `d` step after `d+u`) is a near miss | case becomes `f, n, d+u, d/f` with no lone `d` step | `d+u` then `d` is a legal `f, n, d, d/f` crouch dash now (covered by the new `test_socd_crouch_dash_through_a_dirty_d_step_matches_the_clean_input`). |
| `test_happy_run_back_press_wins_over_held_forward` (renamed `test_happy_run_f_plus_b_is_neutral_then_back_walks_back`) | in Run, `f+b` is a `b` press edge: Run -> Guard with `f` held | `f+b` in Run is Neutral (no Run>Guard cancel); then `b` alone from neutral is `Walk_B` | `f+b` is no longer "b pressed while f is held". Guard from Run still works with a real `f` release then `b`. |
| `test_smoke_atk_golden_hash` | `GOLDEN_COMBAT_HASH` 0xa35a5d944d497e4f | 0x170b284d4673cebe | See the proof. |

Also edited without a rule change: `tests/sim/script_helper.odin` writes `kkk-rec <FORMAT_VERSION>`; `tests/sim/prelude.odin` aliases `canonical_input`; `tests/replay` (below).

## Golden proof

Method: a temporary per-frame dump (every `Fighter` field of both fighters after every step, plus the raw pads of that step), run on the pre-change tree (HEAD) and on the new tree, for each golden script; and for each script a second run with every opposing pair removed by hand from the script input. The dump helper is not in the repo.

| Golden | Script has L+R / U+D? | Result |
| --- | --- | --- |
| `GOLDEN_HASH_900` 0x770c841c5b4b4397 | no (0 ticks) | UNCHANGED: 900 of 900 frames identical, all fields |
| `GOLDEN_KBD_HASH` 0x6626591fe40ec77 | no (0 ticks) | UNCHANGED: 71 of 71 frames identical |
| `GOLDEN_COMBAT_HASH` | yes, 47 ticks | **0xa35a5d944d497e4f -> 0x170b284d4673cebe**. First difference at step 124: P1 `{Right}`, P2 `{Up, Down}` that tick (the first opposite pair of the script, and no earlier tick has one); the only differing field there is P2 `prev_input` 3 -> 0 (raw U+D vs canonical neutral). 776 of 900 frames differ afterwards (the paths diverge). With L+R / U+D removed from the script input the old and the new trees are identical for all 900 frames (0 differing frames), and new-raw == new-stripped for all 900. |

Random differential: 2000 games x 400 frames, `state_hash` compared on every frame, pads random 8-bit values holding 1..10 frames (a third of the games stripped of opposing pairs). Games with no opposite cardinal: 667 games, 266 800 frames, old == new on every frame, 0 differences. Games with at least one: 1333; every one diverged, and in every one the first differing frame is exactly the first tick that held an opposing pair (0 violations of "no difference before the first opposite-cardinal tick").

## Consequences

- Behaviour change only where opposite cardinals are held. Clean inputs (keyboard without ghosting trouble, pad d-pad, leverless with SOCD already resolved) give identical hashes.
- Only `GOLDEN_COMBAT_HASH` moves. `GOLDEN_HASH_900` and `GOLDEN_KBD_HASH` are unchanged.
- No layout change (`Fighter` 164 B, `Game_State` 336 B). The 48-tick ring added later must be fed from the same canonical pad.
- Recordings made before this change (`kkk-rec 1`) no longer load. The only ones in the repo are gitignored `recordings/last.kkkrec` files.
- Tests: new category `socd` (14 tests in `tests/sim/sim_suite_socd_test.odin`, one moved from `sim_test.odin`); `tests/replay` 17 -> 18 (see [tests.md](../systems/tests.md)).
