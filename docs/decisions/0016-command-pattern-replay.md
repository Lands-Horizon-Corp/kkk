# 0016. Command pattern for input: recorder, replay and moveset notation

- **Status:** accepted. Decisions 2 and 5 (raw pads, `0xNN` hex) and the format version are superseded by [ADR 0018](0018-opposite-cardinals-neutral.md) (canonical pad, `kkk-rec 2`).
- **Date:** 2026-12-23

## Context

The user asked for the state pattern and the command pattern "so we can record moveset". The state pattern already exists (ADR 0007: `STATE_TABLE`, `enter_state`, cancel and interrupt tables). Command pattern, both goals chosen by the user: build the input recorder and replay first, then reuse the same text notation for the Phase 2 moveset data (see [moveset.md](../systems/moveset.md)).

## Decision

1. **New package `src/replay`** (imports `sim` only; not imported by `sim`, so the deterministic core is untouched). One `Command` = `{frame, player, input}`: from `frame` on, that player's pad has value `input`. A `Recording` is a fixed array of up to `MAX_COMMANDS` (16384) commands plus `length` in frames. No heap; `apply(cmd, &pads)` is the whole interpreter.
2. **The recorder stores only changes** (`record_frame`, once per sim tick). A neutral 10 000 frame session is zero commands. **[Superseded by ADR 0018]** Originally: junk bits masked, opposing directions KEPT raw because the sim's ring saw raw bits. Now `normalize` = `sim.canonical_input`: junk dropped, L+R and U+D cancelled, so recordings store the canonical pad.
3. **Replay** (`player_start`, `player_next`) rebuilds the pads frame by frame. Same start state (`sim.reset_match`) + same commands = same match, proven by comparing `state_hash` for every frame of 3600 random frames.
4. **Text format** (`.kkkrec`): `kkk-rec 2` (was 1; v1 files are rejected with `Old_Version`, ADR 0018), `length N`, then `<frame> P1|P2 <notation>`; `#` comments allowed. Human-readable, diffable, hand-writable. Parser rejects bad header, bad length, bad line, frames going backwards or past `length`, and more than `MAX_COMMANDS` lines; a failed parse leaves an empty recording.
5. **Notation** (the same one the moveset data will use): directions `f b u d` relative to the fighter (P1 forward = Right, P2 forward = Left), `u/f`, `d/b` etc, `n` neutral, buttons `1 2 3 4` joined by `+`, e.g. `d/f+2`, `1+2`, `u/b+3+4`. [Amended by ADR 0018: the `0xNN` form is never written any more; `parse_input` still accepts and canonicalizes it.] `parse_input(format_input(x)) == normalize(x)` for all 256 pads, both players.
6. **In the game:** `F6` start recording (resets to the start state) / stop + save to `recordings/last.kkkrec` (gitignored); `F7` replay (keyboard ignored while it plays; loads the saved file if nothing was recorded this run) / stop. The HUD shows `REC` and `PLAY` lines. The debug number keys are not recorded (they change state outside the input stream).

## Consequences

- Bug reports, regression tests and tuning comparisons can be a text file.
- Rollback netcode and training-mode dummy recording (Phase 2+) can reuse `Command` and `Recording`.
- A recording is only valid against the sim version that made it: a sim change that moves hashes changes the replayed match (the file stores no sim version yet; add one before sharing replays).
- 17 tests in `tests/replay` (`make test`).
