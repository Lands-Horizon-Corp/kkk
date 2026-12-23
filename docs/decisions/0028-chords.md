# 0028. Chords (`1+2`, `3+4`) and the press resolver

- **Status:** accepted
- **Date:** 2026-12-23

## Context

Phase 4 of the roadmap. Until now `1` and `2` pressed together started `1` (lowest button wins) and `3` + `4` started `3`. Tekken needs a 1-2 frame chord window: `1` on frame N and `2` on N+1 is `1+2`, the first button's frame-0 startup yields to the chord, and the chord overrides single-limb normals inside strings. The input layer (ADR 0016/0018) never touches the attack buttons, the command table is `ATTACKS` (ADR 0017), strings link through `start_attack` (ADR 0019/0024).

## Decision

1. **Data.** `Move_Def.chord` (`Chord`: `None`, `Hands`, `Legs`, last field) plus `CHORD_WINDOW_FRAMES :: 2`. A chord row stores the LOWER button of its pair in `button` and the chord in `chord`. `move_for_command` skips chord rows; the new `chord_for_command(chord, dir)` finds the row (unknown direction falls back to the neutral chord row). `attack_press(id)` gives the pad of a row (tools and tests). `ATTACKS` stays the single table. `Move_Flag.Launches_On_Hit` is new (flag only, the launch itself is Phase 10), `Move_Flags` widened `u8` to `u16`.
2. **Rows 48..53** (source tags are in `Move_Def.source` and `moveset.md`):

   | id | Move | Level | i | Block | Hit | Source |
   | --- | --- | --- | --- | --- | --- | --- |
   | 48 | `1+2` | Mid | 13 | -14 | +12 (launch flag) | Jin_TK8 |
   | 49 | `f+1+2` | High | 14 | -6 | +21 (launch flag) | Jin_TK8, **one hit modelled** (reference has two) |
   | 50 | `d/f+1+2` | Mid | 17 | -12 | +3 | **Placeholder** (Jin has no `d/f+1+2`) |
   | 51 | `b+1+2` | Mid | 23 | -12 | +6 | Jin_TK8, the punch-sabaki window is deferred to Phase 8 |
   | 52 | `3+4` | Mid | 16 | -13 | +3 | **Placeholder** (Jin has no standing `3+4`) |
   | 53 | `d+3+4` | Mid | 15 | -19 | +32 (launch flag) | Jin_TK8, **one hit modelled**, flags `High_Crush` + `Launches_On_Hit` |

3. **`d+3+4` crush.** The reference has no crush frames, so the window 1..53 is a `Placeholder` measured like ADR 0027 (pose, data window and sim crouch cylinder agree on every tick, `squat_test`). It is the existing `High_Crush` window and stays separate from the standing hurt cylinder. The move is a launcher: when Phase 10 adds float rules, a launched defender implies an Airborne state; today only the flag exists. The `Low_Crush` / "js" notion some notes mention is NOT verified against the reference and is not built.
4. **Resolver** (`src/sim/states_combat.odin`). `scan_press()` finds, per attack button, the newest unconsumed press edge within `PRESS_SCAN_FRAMES` (attack buffer 4 + chord window 2) and the direction held on it. A chord needs both edges at most 2 frames apart and the newer within the 4 f buffer; the newest valid chord wins. Otherwise the newest single wins (ties: lowest button). `attack_buffered` returns the winner's row. `buffered_presses` (string links) returns singles only, so **a chord suppresses the link**; a chord pressed inside an open link window (`branch_window_open`) starts at once and takes the link's place, one buffered before the window opens starts when it opens, a late one fires when the move ends. `chord_replace()` (top of `attack_update`) replaces a single that is still in its startup (not a link, not a chord) when the partner edge arrives within 2 frames of its own press, via `start_attack`, so there is no dead frame; the press is consumed so nothing double-fires and a held pair never repeats.
5. **Reserved pairs are inert.** `1+3`, `2+4` (throws, Phase 9) and `1+4`, `2+3` (Heat Burst, Phase 13) start no move and neither single fires, in either order, on the same frame or 1-2 frames apart; both edges are spent. Stance chords `d/b+1+2` (Power Stance, Phase 7), `b+3+4`, `f+3+4` resolve to row 0 and are inert in the same way; `d/b+1+2` is a documented deferral (reference JSON and roadmap). Behaviour change from before: a same-frame `1+3` used to start `1`. **Known deviation:** if a reserved partner arrives 1-2 frames AFTER the first button, the single has already started and shows 1-2 ticks of Attack state (no hit volume, no whiff recorded) before `cancel_single` consumes it and frees the fighter. Delaying every single by the window would break frame data and goldens.
6. **Entry from other states.** Chords use the same attack-press rules as singles (ADR 0022): Run, Guard, Sidestep, Sidewalk, crouch states, landing, rising, stun exits. Chord keys are not stance keys, so no stance-key cancel row eats them. The wake `3+4` chord (WAKE_KICK_DELAY) is a different mechanism and is unchanged.
7. **Render** (`src/anim`): chord rows strike with both limbs (tips spread `CHORD_TIP_SPREAD` 0.08 m, both limbs flagged striking); hands lean in, the double kick leans back with a pelvis hop and lands over `recovery * 5/9` so it does not hover; `d+3+4` takes the full squat (`attack_duck` for chords with `High_Crush`). `blend.odin`: exits from the exempt `Hit_Stun` into a non-exempt state ease in over up to 8 ticks (a random-play sweep found a 0.24 m pelvis step, Hit_Stun to Crouch_Walk).
8. **Golden hashes.** `GOLDEN_HASH_900` and `GOLDEN_KBD_HASH` unchanged. `GOLDEN_COMBAT_HASH` moved `0x899389b7efefa058` to `0xcf8f32bc0962caf5`. Proof: a per-frame dump of both full `Fighter` structs (HEAD 5192008 against this tree) is identical for ticks 0..313; the first divergence is tick 314, P2 pad `{Down, Left, B1, B3}`, a same-frame reserved `1+3`: the old table started `d/f+1`, the resolver keeps it inert.

## Consequences

- Strings that used to chain with a 1-frame-later press now need the second press at least 3 frames after the first (otherwise it is a chord). Tests, `make transitions` and `framedata` link recipes insert `CHORD_WINDOW_FRAMES + 1` idle steps.
- Stance chords and the reserved pairs reserve their input space now, so Phases 7, 9 and 13 only fill in rows.
- Phase 8 owns the `b+1+2` sabaki window; Phase 10 owns the launches.
