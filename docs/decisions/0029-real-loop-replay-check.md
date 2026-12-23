# 0029. Real-loop replay check and the unattended quit

- **Status:** accepted
- **Date:** 2026-12-23

## Context

Every sim test drives `sim.step` directly. Nothing proved that the real game (sokol callbacks, the 60 Hz accumulator in `frame_cb`, the input path, `reset_match`, the replay player) steps the sim exactly like the headless harness. Separately, `make run ARGS="-frames=900"` was seen not to exit while the window was in the background.

## Decision

1. **`-play=<path.kkkrec>`** in `src/main.odin`: `init_cb` loads the file, starts playback through the F7 path (`start_playback`: `reset_match`, `player_start`), keyboard ignored. The sim is stepped by `frame_cb`'s accumulator as in a live match. Every 300 sim steps it prints `HASH <frame> 0x<state_hash>`; when the recording is exhausted (checked BEFORE the next step, so no extra empty-pad step) or `-frames=N` render frames were reached it prints `FINAL frame=<n> hash=0x<state_hash>` and quits.
2. **`tools/replayhash`**: the headless twin (`game:replay` + `sim.step`, same `reset_match`, same lines). `scripts/realloop_check.py` (`make realloop`, `ARGS=` = recordings) runs both for every `assets/recordings/*.kkkrec` and exits non-zero on any difference in FINAL or in the periodic HASH lines, a non-zero exit, a missing FINAL line, or stderr output (LEAK / BAD FREE / WATCHDOG).
3. **Recordings** `assets/recordings/*.kkkrec` (committed text, written by `scripts/gen_recordings.py`, `.gitignore` now ignores only the top-level `/recordings/` runtime folder): `p1_offence`, `p2_offence`, `mixed_session` (seeded mixes of movement, singles, directionals, strings, chords, reserved chords, blocking) and `tour` (every move, chord and string once, long waits so every row really starts). `tests/replay/realloop_test.odin` pins each final `state_hash` (changing sim rules on purpose means updating them with an ADR, like the goldens) and proves the recordings cover at least 40 attack rows, 20 fighter states and contain hits or blocks.
4. **Unattended quit.** Finding: with the window hidden (macOS `visible = false`, reproduced) sokol stops calling `frame_cb`, so a frame-count quit never fires. A visible background window runs normally (240 / 900 / 1800 frames exit after 4.4 / 15.2 / 30.1 s). Fix: a watchdog thread (`-seconds=N`, armed automatically as `frames / 60 * 3 + 10` s for `-frames=N` and `length / 60 * 3 + 10` s for `-play`) prints `WATCHDOG` to stderr and `os.exit(3)` after the deadline, independent of the display link. Sim behaviour untouched.

## Consequences

- A match between real and headless hashes proves integration (pacing cannot change the result: the sim only advances in whole fixed ticks, and the replay supplies the pads). It does not prove feel, render, or live keyboard input.
- `make realloop` needs a visible window and takes about 200 s (12 100 sim frames at 60 Hz).
- Goldens unchanged, no sim change.
