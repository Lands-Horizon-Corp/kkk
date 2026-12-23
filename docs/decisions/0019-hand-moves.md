# 0019. Hand moves: command table, directional singles, string links (roadmap Phase 1)

- **Status:** accepted
- **Date:** 2026-12-23

## Context

[roadmap.md](../roadmap.md) Phase 1 asks for the hand moves on buttons `1` (left punch) and `2` (right punch): the neutral jabs, directional singles (`d/f+1`, `d/f+2`, `f+2`, `b+2`, `b+1`, `d+1`, `d/b+2`) and four strings (`1,2`, `2,1`, `d/b+2,2`, `b+2,1`), with the `i10` punish floor as the goal. Until now buttons 1..4 were four fixed graybox rows (`1` High, `2` Mid, `3` Low, `4` Absolute) chosen by the button alone. User decisions (roadmap lock-in, 2026-12-23): the game stays health-free (`damage` / `chip_on_block` inert), hit levels stay High / Mid / Low / Absolute (no `sl`, no throw), buffers stay 4 / 6 / 16 f, opposite cardinals are neutral (ADR 0018), movement is finished, Jin numbers are archetype defaults only (tag the source), buttons 3 and 4 stay exactly as they are until Phase 2.

## Decision

1. **The move table IS the command table.** `Move_Def` (ADR 0017) gets `button`, `dir` (`Cmd_Dir`: Neutral, F, B, D, DF, DB), `link_to`, `cancel_until_frame` and `source` (`Move_Source`: Graybox, Jin_TK8, Placeholder); `Move_Flag` gets `Launches_On_CH` and `String_Link`. `move_for_command(button, dir)` scans `ATTACKS` for the row with that button and exactly that direction, else returns the neutral row of the button (id 1..4). No second table, so one row holds the data and its input.
2. **Row ids.** Rows 1..4 stay the neutral move of each button (so `attack_button(id)`, `ATTACK_BUTTONS` and every `atk` 1..4 test keep their meaning); rows 5..8 stay the wake attacks; rows 9..15 are the directional singles, rows 16..19 the string links. `is_move_row(id)` (1..4 and 9..) is what `Attack` accepts as `atk` (sanitized); the wake rows 5..8 only exist in their own states. No layout change: `Fighter` stays 164 B, `Game_State` 336 B, no new field (`atk` is an `i32` and already held the row).
3. **Direction is read on the press-edge frame.** `attack_buffered(f, idx)` still returns the newest unconsumed press edge within `ATTACK_BUFFER_FRAMES` (4; ties: lowest button), and the direction used is the (canonical, ADR 0018) pad of THAT frame, relative to the fighter. A direction that arrives after the button does not rewrite the choice. `u`, `u/f`, `u/b` and any direction without a row for that button select the neutral move (`d+2`, `f+1`, `d/b+1` do not exist and fall back to `2` / `1`). `f+b` and `u+d` are already neutral before the ring, so they never select `f+` / `b+` moves. Direction priority is therefore "exact match, else neutral" (roadmap input priority 5 over 6); the ground rule list is unchanged (`attack_start` stays the first rule).
4. **Strings are link rows.** A string starter row (`1`, `2`, `b+2`, `d/b+2`) names its follow-up with `link_to`; the follow-up row (flag `String_Link`) is a full `Move_Def` of its own: its own startup (counted from the link step), active, recovery, hit level, block / hit stun, pushback and volume, so its advantage is measured from the link. `cancel_from_frame` .. `cancel_until_frame` (Tekken numbering, entry step = frame 1) is the window in which a press of the follow-up's button links; a press up to 4 f earlier is buffered into the window. `attack_update` takes the link: `start_attack(link)`, which spends the press (`consume_inputs`) so it fires once, restarts `state_frame` and `has_hit` (one hit per move instance stays) and realigns the facing like any attack start. The window never opens before the starter's active frames are over (`cancel_from_frame >= startup + active`, a test), so a link never discards the starter's only hit, and it ends before the move does (`cancel_until_frame < total`). A press after the window is an ordinary press: it starts the neutral move of that button once the fighter is free (the 4 f buffer), never the link row. Link rows are never a command (`move_for_command` skips them). **Whiffed starter: the follow-up still comes out** (a string is a press timing, not a hit confirm); a starter that was interrupted by a hit is gone, so no link follows; a blocked starter links normally and a starter that blocked and recovered past its window does not. `start_attack` now writes `atk` / `has_hit` AFTER `enter_state(.Attack)` because re-entering Attack runs `attack_exit`, which clears them.
5. **Counter-hit launch is declared, not built.** `d/f+2` carries `Launches_On_CH` and a `ch_hitstun` (36 f, +11 on CH); only the hitstun applies (juggles are Phase 10, the flag has no reader yet). `d/f+1` has `ch_hitstun` 25 (+6 on CH, reference).
6. **Provenance.** `Move_Source` tags each row: `Jin_TK8` = the startup and the block / hit advantage come from `assets/moves/reference/jin_tk8.json` (active and recovery are ours, split so the advantage comes out exactly); `Placeholder` = our own number (`f+2`, `d+1`, and `d/f+2` whose roadmap `i15` differs from the reference `i16~17`); `Graybox` = rows 3..8. Retuned per Filipino fighter later.
7. **WS+1 / WS+2 are not built** (hands out of the crouch rise, Phase 6): `Rising` ignores attack presses, as before.
8. **Hand-move table** (numbers are `frame_advantage` of the data, checked against the sim by `make framedata`):

   | Input | Level | Start | Active | Recov | Block | Hit | CH | Source |
   | --- | --- | --- | --- | --- | --- | --- | --- | --- |
   | `1` | High | 10 | 2 | 15 | +1 | +8 | +8 | Jin_TK8 |
   | `2` | High | 10 | 2 | 17 | 0 | +9 | +9 | Jin_TK8 |
   | `d/f+1` | Mid | 13 | 2 | 16 | -3 | +4 | +6 | Jin_TK8 |
   | `d/f+2` | Mid | 15 | 2 | 22 | -9 | +6 | +11 | Placeholder |
   | `f+2` | High | 14 | 2 | 18 | -6 | +4 | +4 | Placeholder |
   | `b+2` | Mid | 15 | 2 | 20 | -11 | 0 | 0 | Jin_TK8 |
   | `b+1` | High | 12 | 2 | 17 | -9 | +2 | +2 | Jin_TK8 |
   | `d+1` | Mid | 16 | 2 | 18 | -8 | +2 | +2 | Placeholder |
   | `d/b+2` | Mid | 16 | 2 | 20 | -10 | -4 | -4 | Jin_TK8 |
   | `1,2` (link, from f12..20 of `1`) | High | 4 | 2 | 17 | -3 | +6 | +6 | Jin_TK8 |
   | `2,1` (link, f12..22 of `2`) | Mid | 5 | 2 | 18 | -3 | +6 | +6 | Jin_TK8 |
   | `d/b+2,2` (link, f18..28 of `d/b+2`) | High | 7 | 2 | 24 | -12 | -7 | -7 | Jin_TK8 |
   | `b+2,1` (link, f17..29 of `b+2`) | Mid | 6 | 2 | 20 | -9 | +2 | +2 | Jin_TK8 |

9. **Geometry.** Each hand move is a sphere on the ground plane (reach 0.95-1.05 m, radius 0.35-0.40 m) with the level's vertical band (High 1.2-1.7 m is ducked by Crouch / Crouch_Block, Mid 0.6-1.3 m hits crouchers); the 0.9 m pushbox is separate. The 4-level defence matrix is unchanged. Anim: the limb follows `row.button` (1 = left hand, 2 = right hand), and a Mid-level punch sinks and steps in like the right hand always did (the left-hand look alone missed a 0.95 m target by 6 cm; `test_anim_ik_reaches_targets` caught it).
10. **Migration of the old graybox Mid.** The old row 2 (Mid) is replaced by the `2` right jab (High); every test that used it as "the Mid" now uses `d/f+1` (row 9, via `LEVEL_ROWS` and `move_input` in `sim_suite_block_test.odin`). The list of edited tests is in the journal entry of 2026-12-23.

## Consequences

- **Golden hashes.** `GOLDEN_KBD_HASH` is unchanged (no attack bits). `GOLDEN_HASH_900` (its script presses `{Right, B1}`) and `GOLDEN_COMBAT_HASH` change; both are proved with per-frame dumps (every Fighter field of both fighters, old tree = HEAD vs new): first difference at frame index 181 of the 900 script (the first jab, pressed at 172, lands: `stun_len` 24 -> 26) and at index 314 of the combat script (the first d/f+1 from a free state selects row 9 instead of row 1); with the hand moves ablated behind a temporary switch (rows 1 / 2 back to the old data, direction selection off, links off) the new tree is identical to the old one for all frames of all three scripts. The ablation switch is not in the repo.
- Rows 1 and 2 change length (jab 25 -> 27 f, active 3 -> 2; the old Mid is gone from the buttons), so the transitions matrix (`Attack` 25 f -> 27 f) and `make framedata` section 10.6 move; no new DEAD FRAME / FLICKER / STUCK / ASYMMETRY flag.
- Direction on the press frame means d/f+1 needs the direction held on the same frame as the button (or earlier, within the held pad); a late direction gives the neutral move. That is the Tekken behaviour and stays consistent with the 16-frame ring; a larger direction leniency would be an input rule and needs its own ADR (with the Phase 4 chord window).
- Link windows are data, so per-fighter tuning needs no code. A string is not a true combo: the data guarantees nothing about the defender's stun at the link frame (the second hit hits a defender in hitstun or blockstun, and restarts the stun); frame traps are a property of the numbers.
- Open: left-hand Mid punches use the right-hand body motion in the rig (no window verification of the look); CH launch (Phase 10); WS hands (Phase 6); string branches and delays (Phase 3); chord `1+2` (Phase 4, today a simultaneous `1` and `2` start the lowest button, `1`).
