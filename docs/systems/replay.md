# System: Replay / input commands

- **Package:** `src/replay` (ADR 0016). Tests: `tests/replay` (17). Used by `src/main.odin` only.
- **Status:** built (recorder, playback, text file, F6/F7). Moveset matching (notation as data) is Phase 2.

## Pattern map

| Pattern | Where |
| --- | --- |
| State | `src/sim` (ADR 0007): one handler per `Fighter_State`, `enter_state` is the only writer, cancel / interrupt tables |
| Command | `src/replay`: `Command {frame, player, input}`, `apply`, `Recording`, `Player` |

## Use

- `F6`: start recording (match resets to the start state). `F6` again: stop and save `recordings/last.kkkrec`.
- `F7`: replay the recording (loads the saved file if nothing was recorded this run). `F7` again: stop. The keyboard is ignored while playing.
- Number-row debug keys (reset / fall) are not part of the input stream and are not recorded.

## File format (`.kkkrec`)

```text
kkk-rec 2
length 600
# comment
0 P1 f
3 P1 n
4 P1 f
12 P1 d/f+2
13 P1 n
```

- One line per Command: frame, `P1`/`P2`, notation. Frames never go backwards and stay below `length`. The pad keeps its value until the next command for that player.
- Notation: `n`, `f b u d`, `u/f u/b d/f d/b`, buttons `1 2 3 4` joined with `+` (`d/f+2`, `1+2`, `u/b+3+4`). Directions are relative to the fighter (P1 forward = Right, P2 forward = Left), so the same text works for both sides. `0xNN` is a raw pad byte: never written (recordings hold the canonical pad, ADR 0018), still accepted when parsing and canonicalized.

## API (sim-independent, no heap)

`record_frame(r, inputs)` once per sim tick, `player_start` / `player_next`, `to_text` / `from_text` (strings), `save` / `load` (files), `format_input` / `parse_input` (notation).

## Limits and rules

- `MAX_COMMANDS` 16384. When full, recording stops (`overflow`) and what was captured stays valid.
- Same start state + same commands = same match (`state_hash` equal on every frame of 3600 random frames, tested). Changing sim rules changes what an old recording does; there is no sim-version field yet.
- Recordings store the CANONICAL pad (`normalize` = `sim.canonical_input`, ADR 0018): junk bits dropped, `L+R` / `U+D` cancelled to neutral, buttons untouched. Format version 2 (`kkk-rec 2`). A `kkk-rec 1` file (raw pads, made against the pre-ADR-0018 sim) is rejected with `Parse_Error.Old_Version` and leaves an empty recording; it is not migrated.

## Next (Phase 2, moveset)

Moves become data written in the same notation (`d/f+2`, `f,f+1`). A move matcher reads the last frames of the 16-frame input ring and starts the attack state; recordings can then be pasted into a move list or used as training-dummy playback. See [moveset.md](moveset.md).
