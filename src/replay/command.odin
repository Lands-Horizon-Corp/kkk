package replay

// COMMAND PATTERN for input (ADR 0016). One Command = "from frame F on, player P's pad is X". A Recording is
// the ordered list of the Commands a session produced; replaying = executing them in frame order against the
// two pads and feeding the result to sim.step. The sim is deterministic (ADR 0004), so the same Commands from
// the same start state always give the same match. Fixed buffer, no heap, no floats: safe to keep in the App.

import "game:sim"

MAX_COMMANDS :: 16384 // ~27 minutes of a player changing the pad every 6 frames on both pads
FORMAT_VERSION :: 2 // v2 = canonical pads (ADR 0018); v1 (raw pads) is rejected

Command :: struct {
	frame:  u32, // first frame the pad has this value
	player: u8, // 0 = P1, 1 = P2
	input:  sim.Input,
}

Recording :: struct {
	cmds:     [MAX_COMMANDS]Command,
	count:    int,
	length:   u32, // number of frames recorded (a replay ends after this many)
	last:     [2]sim.Input, // pad value after the last command (the recorder only emits changes)
	overflow: bool, // MAX_COMMANDS reached: recording stopped, what was captured is still valid
}

// Executes one command: sets that player's pad. The whole "interpreter" of the pattern.
apply :: proc "contextless" (c: Command, pads: ^[2]sim.Input) {
	if c.player < 2 {
		pads[c.player] = c.input
	}
}

recording_reset :: proc "contextless" (r: ^Recording) {
	r.count = 0
	r.length = 0
	r.last = {}
	r.overflow = false
}

// The pad value as the sim sees it (ADR 0018): junk bits dropped and opposite cardinals cancelled to
// neutral, exactly `sim.canonical_input`. Recordings store this value, so they never hold L+R / U+D.
normalize :: proc "contextless" (inp: sim.Input) -> sim.Input {
	return sim.canonical_input(inp)
}

// Call once per sim tick with the inputs that tick used. Frame number = frames recorded so far.
// Returns false once the buffer is full (the frame is NOT recorded).
record_frame :: proc "contextless" (r: ^Recording, inputs: [2]sim.Input) -> bool {
	if r.overflow {
		return false
	}
	frame := r.length
	for i in 0 ..< 2 {
		v := normalize(inputs[i])
		if v == r.last[i] {
			continue
		}
		if r.count >= MAX_COMMANDS {
			r.overflow = true
			return false
		}
		r.cmds[r.count] = {frame, u8(i), v}
		r.count += 1
		r.last[i] = v
	}
	r.length = frame + 1
	return true
}

// Playback cursor. Holds the pads between commands.
Player :: struct {
	rec:    ^Recording,
	cursor: int,
	frame:  u32,
	pads:   [2]sim.Input,
}

player_start :: proc "contextless" (rec: ^Recording) -> Player {
	return {rec = rec}
}

// The inputs for the next sim tick. ok = false when the recording is finished.
player_next :: proc "contextless" (p: ^Player) -> (inputs: [2]sim.Input, ok: bool) {
	if p.rec == nil || p.frame >= p.rec.length {
		return {}, false
	}
	for p.cursor < p.rec.count && p.rec.cmds[p.cursor].frame <= p.frame {
		apply(p.rec.cmds[p.cursor], &p.pads)
		p.cursor += 1
	}
	p.frame += 1
	return p.pads, true
}
