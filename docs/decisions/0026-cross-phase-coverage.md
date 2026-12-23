# 0026. Cross-phase coverage (Phases 1 to 3 together)

- **Status:** accepted
- **Date:** 2026-12-23

## Context

The Phase 1 (hand), 2 (leg) and 3 (string) tests each proved their own phase. The combination fuzz (`tests/combo` families, trans2, tests/anim `combo_test`) had movement, Phase 1 and Phase 2 families but none of the 15 Phase 3 strings, so no string was ever chained with a movement state, another move or an opponent in a fuzz run.

## Decision

1. **Families.** 15 families appended to `FAMILIES` in `tests/combo/combo.odin` (the DEFENCES indices stay valid): `1,3  1,d+3  1,3,4  1,2,3  1,2,4  2,4  2,1,4  d/f+1,4  d/b+2,3  d/b+2,2,3  3,1  3,1,4  1,3,2  1,3,2,1  1,3,2,1,4`, each pressed on the first step of every branch window. 45 to 60 families: 3600 ordered pairs x 3 gaps x P1 / P2, interaction x 11 defences, and the anim smoothness pairs now cover them.
2. **New category `xphase`** (`tests/sim/sim_suite_xphase_test.odin`, 11 tests), no change to `src/sim`:
   - every move row is reachable by a family and each Phase 3 family plays exactly its own chain, hit or whiff;
   - (a) every command from every movement state (reached by pad play and placed), starts the right row or is rejected by a documented rule (lockout longer than the 4 f buffer: the press is lost, a later press starts; full crouch + press without Down goes through Rising; a direction key that completes a double tap becomes the dash / backdash); link rows are never started from a movement state;
   - (b) 60 seeds x 600 frames of random mixed chains (family chains and raw random pads, four start geometries), both players: invariants every frame, no stuck state, one hit per move, a press fires once, a link only from its parent, `1,d+3` needs Down and `1,3` yields to it;
   - (c) the same stream twice gives the same hash every frame, P1 / P2 mirror, rollback from a random frame;
   - (d) hit level matrix of every move row against Guard, Crouch_Block, Crouch, Back-turned and Bt_Crouch;
   - (e) the `movement.md` attack table equals the data and the real sim (every cell re-measured);
   - (f) hand > string > kick chains and low / mid / high mixups on a stand and a crouch guard.
3. **Sheets.** 7 `seq_xphase_*` presets (`src/shots/preset.odin`) are rendered by `make sequences`.

## Consequences

- No gameplay change, no golden moved.
- Known gap, not a bug: `d+1`, `d/b+2`, `d/b+4`, `d/f+3`, `d/f+4`, `1,3` and `3,1,4` look crouched (ADR 0025) but have no `High_Crush`; only `d+3` / `d+4` do, and their crush window ends before the squat pose does. Resolved by [ADR 0027](0027-crush-windows-vs-shallow-poses.md).
- Not judged: real-time feel (the headless rasterizer shows poses, not 60 Hz motion).
