# 0034. Phase 6a: 48-tick direction ring, Unbufferable flag, WS / FC attack rows

- **Status:** accepted (feel questions open, see "Open")
- **Date:** 2026-12-25

## Context

Phase 6 builds attacks out of movement states. Slice 6a needs three things: a longer direction history (hold lengths for crouch dash, run and long holds in later slices), a way to say a motion or stance move cannot be started from an input buffered during recovery or stun, and the first attacks off the Crouch / Rising states (`WS+1`, `WS+2`, `WS+4`, `FC.d/f+4`). Roadmap decisions 3 (separate ring), 6 (just frames, not in this slice) and 7 (ring fed from the canonical post-SOCD pad, ADR 0018) apply.

## Plan and reuse

Reused: `read_step_input` (one writer of the 16 ring), `move_for_command` / `scan_press` (the move table is the command table), the Rising window and `FULL_CROUCH_FRAMES`, ADR 0031 `resume` and clean cancel, ADR 0027 crush windows. New: the 48 ring, `Move_Flag.Unbufferable`, `Move_Def.stance`, `Fighter.free_mark`.

## Decision

1. **`Fighter.input_hist48: [48]u16`**, written next to the 16 ring from the same canonical pad, indexed by `hist_n % 48`. The 16 ring is unchanged. Pure `proc "contextless"` queries: `hist48_input`, `dir_pressed_at48`, `dir_hold_ticks_at`, `dir_hold_ticks`, `neutral_ticks_at`, `press_ago48`. `sanitize` masks the ring. Both new fields sit LAST in `Fighter`, so the first 192 bytes keep the old layout (`sim.test_legacy_hash` hashes that prefix). `Fighter` is 292 bytes, `Game_State` 592.
2. **`Unbufferable`.** `Fighter.free_mark` is the history tick of the last change from a non-actionable state (attack, stun, wake, ...) to an actionable one (`is_actionable`). A press older than `free_mark` is buffered. `move_for_command(.., buffered)` skips an Unbufferable stance row for a buffered press and falls to the plain row, so no press is lost and none fires twice.
3. **Stance rows.** `Move_Def.stance` is `Any`, `Full_Crouch` or `Rising`. `press_stance` derives it from the fighter (Rising state, or a crouch held `FULL_CROUCH_FRAMES` ticks past the pending window). A stance row wins over a plain row of the same button and direction. Rows 54..57: `WS+1` (i13 Mid), `WS+2` (i14 Mid, launcher), `WS+4` (i11 Mid), `FC.d/f+4` (i21 Low, whole-move high crush). Numbers come from `jin_tk8.json` and carry `source = Jin_TK8`. The reference has no FC `d/b` row, none was built. WS strings are Phase 7, `WS+3` is not in the reference.
4. **Rising attack (`RISING_ATTACK`, default on).** Before this ADR a button pressed in Rising was lost (the start of an attack was refused). Now it starts the WS row, or the plain row if no WS row matches. `cancel_single` expires a restored Rising window. A move started from Rising keeps the crouch hurt cylinder until `CROUCH_START_HURT_FRAMES` ticks after the release.

## Golden proof

The layout change moves every golden by size alone. Proof that nothing else moved: `legacy_hash` (header plus the first 192 bytes of each fighter) equals the old goldens for the 900-tick and keyboard runs (`GOLDEN_HASH_900`, `GOLDEN_KBD_HASH` pinned as `LEGACY_*`). The combat golden moves because of the Rising attack: a per-tick dump of the legacy bytes, state, attack and frame over 900 ticks first differs at tick 82 (P2 releases a full crouch with `f+1`: old Rising and the press lost, new Attack row 1 at once). With `-define:RISING_ATTACK=false` the dump has 0 differing lines of 1800 and the legacy hash equals the old golden. The new full-layout goldens are in `tests/sim`.

## Consequences

- `make framedata` shows 57 rows, 0 new deviations. Generated pages are regenerated (`framedata`, `movement`, `input-latency`, `transitions`).
- Category `p6a` (29 tests).
- Input latency: Rising attack first accepting step 7 to 1.

## Open

- A press made before Rising starts is plain (Unbufferable): feel check.
- `WS+3` and `WS` plus a direction are plain moves.
- `d+button` from Rising is the crouch move.
- Not built: 6b crouch dash and just frames (`df#2`, own ADR), 6c, 6d, 6e.
