package replay_tests

import "core:strings"
import "core:testing"
import "game:replay"
import "game:sim"

// xorshift for deterministic pseudo-random pads (no core:math/rand: the stream must be identical everywhere)
rng: u32

rnd :: proc() -> u32 {
	rng ~= rng << 13
	rng ~= rng >> 17
	rng ~= rng << 5
	return rng
}

// A realistic pad stream: holds a value for 1..24 frames, then changes. `dirty` also sets the 8 junk bits and
// opposing directions the way a fuzzer would.
make_stream :: proc(n: int, seed: u32, dirty: bool) -> [dynamic][2]sim.Input {
	rng = seed
	out := make([dynamic][2]sim.Input, 0, n)
	cur: [2]sim.Input
	hold: [2]int
	for _ in 0 ..< n {
		for p in 0 ..< 2 {
			if hold[p] <= 0 {
				v := rnd()
				cur[p] = transmute(sim.Input)u16(v & (dirty ? 0xFFFF : 0xFF))
				hold[p] = int(rnd() % 24) + 1
			}
			hold[p] -= 1
		}
		append(&out, cur)
	}
	return out
}

// Runs the stream through the sim, returns the hash after every frame.
run_hashes :: proc(stream: [][2]sim.Input) -> [dynamic]u64 {
	g: sim.Game_State
	sim.init(&g)
	out := make([dynamic]u64, 0, len(stream))
	for inp in stream {
		sim.step(&g, inp)
		append(&out, sim.state_hash(&g))
	}
	return out
}

record_all :: proc(r: ^replay.Recording, stream: [][2]sim.Input) {
	replay.recording_reset(r)
	for inp in stream {
		replay.record_frame(r, inp)
	}
}

play_all :: proc(r: ^replay.Recording) -> [dynamic][2]sim.Input {
	out := make([dynamic][2]sim.Input, 0, int(r.length))
	p := replay.player_start(r)
	for {
		inp, ok := replay.player_next(&p)
		if !ok {break}
		append(&out, inp)
	}
	return out
}

// ---------------------------------------------------------------- notation

@(test)
test_happy_notation_known_strings :: proc(t: ^testing.T) {
	cases := [?]struct {
		inp:    sim.Input,
		player: int,
		want:   string,
	}{
		{{}, 0, "n"},
		{{.Right}, 0, "f"},
		{{.Right}, 1, "b"},
		{{.Left}, 0, "b"},
		{{.Down, .Right, .B2}, 0, "d/f+2"},
		{{.Down, .Left, .B2}, 1, "d/f+2"},
		{{.B1, .B2}, 0, "1+2"},
		{{.Up, .Left, .B3, .B4}, 0, "u/b+3+4"},
		{{.Down, .Left}, 0, "d/b"},
	}
	for c in cases {
		n := replay.format_input(c.inp, c.player)
		testing.expect_value(t, replay.notation_string(&n), c.want)
		back, ok := replay.parse_input(c.want, c.player)
		testing.expect(t, ok)
		testing.expect_value(t, back, replay.normalize(c.inp))
	}
}

@(test)
test_happy_notation_roundtrip_all_pads :: proc(t: ^testing.T) {
	for v in 0 ..< 256 {
		for player in 0 ..< 2 {
			inp := transmute(sim.Input)u16(v)
			n := replay.format_input(inp, player)
			s := replay.notation_string(&n)
			back, ok := replay.parse_input(s, player)
			testing.expectf(t, ok, "pad %d P%d: `%s` did not parse", v, player + 1, s)
			testing.expectf(t, back == replay.normalize(inp), "pad %d P%d: `%s` != normalize", v, player + 1, s)
		}
	}
}

@(test)
test_sad_notation_rejects_garbage :: proc(t: ^testing.T) {
	bad := [?]string{"", "+", "x", "5", "0", "f+f", "d/f/b", "1+1", "d/f+", "+2", "2+d/f", "n+n", "F", "d/f +2", "u/d", "1++2", "f+2+5"}
	for s in bad {
		_, ok := replay.parse_input(s, 0)
		testing.expectf(t, !ok, "`%s` must not parse", s)
	}
}

@(test)
test_poison_normalize_is_canonical_input :: proc(t: ^testing.T) {
	junk := transmute(sim.Input)u16(0xFFFF)
	testing.expect_value(t, replay.normalize(junk), sim.Input{.B1, .B2, .B3, .B4}) // junk dropped, L+R and U+D cancelled
	testing.expect_value(t, replay.normalize({.Left, .Right, .Up}), sim.Input{.Up}) // ADR 0018
	for v in 0 ..< 0x10000 {
		inp := transmute(sim.Input)u16(v)
		testing.expect(t, replay.normalize(inp) == sim.canonical_input(inp))
	}
}

@(test)
test_poison_hex_notation_parses_canonical_and_never_written :: proc(t: ^testing.T) {
	// legacy / hand-written 0xNN with opposing directions: accepted, canonicalized on load
	back, ok := replay.parse_input("0x1C", 1)
	testing.expect(t, ok)
	testing.expect_value(t, back, sim.Input{.B1})
	back, ok = replay.parse_input("0x03", 0) // U+D
	testing.expect(t, ok)
	testing.expect_value(t, back, sim.Input{})
	// format never writes hex: every pad has a notation
	for v in 0 ..< 256 {
		n := replay.format_input(transmute(sim.Input)u16(v), 0)
		s := replay.notation_string(&n)
		testing.expectf(t, !strings.has_prefix(s, "0x"), "pad %d wrote hex `%s`", v, s)
	}
	n := replay.format_input({.Left, .Right, .B1}, 0)
	testing.expect_value(t, replay.notation_string(&n), "1")
	for bad in ([?]string{"0x", "0x9", "0x91Z", "0xzz", "0x1g", "0X91", "0x-1"}) {
		_, ok2 := replay.parse_input(bad, 0)
		testing.expectf(t, !ok2, "`%s` must not parse", bad)
	}
}

@(test)
test_poison_recorder_stores_canonical_pad :: proc(t: ^testing.T) {
	r := new(replay.Recording)
	defer free(r)
	replay.record_frame(r, {{.Left, .Right, .B1}, {}})
	replay.record_frame(r, {{.Left, .B1}, {}})
	testing.expect_value(t, r.count, 2)
	testing.expect_value(t, r.cmds[0].input, sim.Input{.B1})
	testing.expect_value(t, r.cmds[1].input, sim.Input{.Left, .B1})
	replay.record_frame(r, {{.Up, .Down, .Left, .Right, .B1}, {}}) // canonical = B1, differs from Left+B1: one command
	testing.expect_value(t, r.count, 3)
	testing.expect_value(t, r.cmds[2].input, sim.Input{.B1})
	replay.record_frame(r, {{.Up, .Down, .B1}, {}}) // canonical = B1 again: no new command
	testing.expect_value(t, r.count, 3)
}

// ---------------------------------------------------------------- recorder / player

@(test)
test_zero_empty_recording_plays_nothing :: proc(t: ^testing.T) {
	r := new(replay.Recording)
	defer free(r)
	p := replay.player_start(r)
	_, ok := replay.player_next(&p)
	testing.expect(t, !ok)
	empty: replay.Player // rec = nil
	_, ok = replay.player_next(&empty)
	testing.expect(t, !ok)
}

@(test)
test_zero_neutral_recording_has_no_commands :: proc(t: ^testing.T) {
	r := new(replay.Recording)
	defer free(r)
	for _ in 0 ..< 100 {
		replay.record_frame(r, {})
	}
	testing.expect_value(t, r.count, 0)
	testing.expect_value(t, r.length, 100)
	played := play_all(r)
	defer delete(played)
	testing.expect_value(t, len(played), 100)
}

@(test)
test_happy_only_changes_are_commands :: proc(t: ^testing.T) {
	r := new(replay.Recording)
	defer free(r)
	for _ in 0 ..< 5 {replay.record_frame(r, {{.Right}, {}})}
	for _ in 0 ..< 5 {replay.record_frame(r, {{.Right, .B1}, {}})}
	for _ in 0 ..< 5 {replay.record_frame(r, {{}, {.Left}})}
	testing.expect_value(t, r.count, 4) // P1 0, P1 5, P1 10 back to neutral, P2 10
	testing.expect_value(t, r.cmds[0], replay.Command{0, 0, {.Right}})
	testing.expect_value(t, r.cmds[1], replay.Command{5, 0, {.Right, .B1}})
	testing.expect_value(t, r.cmds[2], replay.Command{10, 0, {}})
	testing.expect_value(t, r.cmds[3], replay.Command{10, 1, {.Left}})
}

@(test)
test_happy_playback_returns_recorded_stream :: proc(t: ^testing.T) {
	r := new(replay.Recording)
	defer free(r)
	stream := make_stream(1500, 0x1234, false)
	defer delete(stream)
	record_all(r, stream[:])
	played := play_all(r)
	defer delete(played)
	testing.expect_value(t, len(played), len(stream))
	for i in 0 ..< len(stream) {
		want := [2]sim.Input{replay.normalize(stream[i][0]), replay.normalize(stream[i][1])}
		if played[i] != want {
			testing.expectf(t, false, "frame %d differs", i)
			break
		}
	}
}

@(test)
test_poison_junk_bits_never_recorded :: proc(t: ^testing.T) {
	r := new(replay.Recording)
	defer free(r)
	replay.record_frame(r, {transmute(sim.Input)u16(0xFF00), {}})
	testing.expect_value(t, r.count, 0)
	replay.record_frame(r, {transmute(sim.Input)u16(0xFF01), {}}) // junk + Up
	testing.expect_value(t, r.count, 1)
	testing.expect_value(t, r.cmds[0].input, sim.Input{.Up})
}

@(test)
test_sad_overflow_stops_and_keeps_valid_prefix :: proc(t: ^testing.T) {
	r := new(replay.Recording)
	defer free(r)
	ok := true
	frames := 0
	for ok && frames < replay.MAX_COMMANDS * 2 {
		ok = replay.record_frame(r, {frames % 2 == 0 ? sim.Input{.Up} : sim.Input{}, {}})
		frames += 1
	}
	testing.expect(t, r.overflow)
	testing.expect_value(t, r.count, replay.MAX_COMMANDS)
	testing.expect(t, !replay.record_frame(r, {{.Down}, {}})) // stays stopped
	played := play_all(r)
	defer delete(played)
	testing.expect_value(t, u32(len(played)), r.length)
}

// ---------------------------------------------------------------- determinism through the sim

@(test)
test_sync_replay_reproduces_live_hashes :: proc(t: ^testing.T) {
	r := new(replay.Recording)
	defer free(r)
	stream := make_stream(3600, 0xC0FFEE, true)
	defer delete(stream)
	live := run_hashes(stream[:]) // the raw stream, opposing directions and all (the sim masks junk bits itself)
	defer delete(live)
	record_all(r, stream[:])
	played := play_all(r)
	defer delete(played)
	again := run_hashes(played[:])
	defer delete(again)
	testing.expect_value(t, len(again), len(live))
	for i in 0 ..< len(live) {
		if live[i] != again[i] {
			testing.expectf(t, false, "replay diverged at frame %d", i)
			break
		}
	}
}

// ---------------------------------------------------------------- text format

@(test)
test_happy_text_roundtrip_is_lossless :: proc(t: ^testing.T) {
	a := new(replay.Recording)
	b := new(replay.Recording)
	defer free(a)
	defer free(b)
	stream := make_stream(2400, 0x5EED, true)
	defer delete(stream)
	record_all(a, stream[:])
	sb: strings.Builder
	strings.builder_init(&sb)
	defer strings.builder_destroy(&sb)
	replay.to_text(a, &sb)
	err := replay.from_text(strings.to_string(sb), b)
	testing.expect_value(t, err, replay.Parse_Error.None)
	testing.expect_value(t, b.count, a.count)
	testing.expect_value(t, b.length, a.length)
	for i in 0 ..< a.count {
		if a.cmds[i] != b.cmds[i] {
			testing.expectf(t, false, "command %d differs", i)
			break
		}
	}
	// and it is stable: text -> parse -> text gives the same text
	sb2: strings.Builder
	strings.builder_init(&sb2)
	defer strings.builder_destroy(&sb2)
	replay.to_text(b, &sb2)
	testing.expect_value(t, strings.to_string(sb2), strings.to_string(sb))
}

@(test)
test_happy_text_handwritten_moveset_plays :: proc(t: ^testing.T) {
	text := "kkk-rec 2\n# hand written: forward dash then a launcher\nlength 40\n\n0 P1 f\n3 P1 n\n4 P1 f\n12 P1 d/f+2\n13 P1 n\n"
	r := new(replay.Recording)
	defer free(r)
	testing.expect_value(t, replay.from_text(text, r), replay.Parse_Error.None)
	played := play_all(r)
	defer delete(played)
	testing.expect_value(t, len(played), 40)
	testing.expect_value(t, played[0][0], sim.Input{.Right})
	testing.expect_value(t, played[3][0], sim.Input{})
	testing.expect_value(t, played[12][0], sim.Input{.Down, .Right, .B2})
	testing.expect_value(t, played[39][0], sim.Input{})
}

@(test)
test_sad_text_rejects_bad_files :: proc(t: ^testing.T) {
	cases := [?]struct {
		text: string,
		want: replay.Parse_Error,
	}{
		{"", .Bad_Header},
		{"kkk-rec 3\nlength 1\n", .Bad_Header},
		{"kkk-rec 1\nlength 1\n", .Old_Version}, // raw-pad v1 files are rejected, not migrated (ADR 0018)
		{"kkk-rec 0\nlength 1\n", .Bad_Header},
		{"hello\nlength 1\n", .Bad_Header},
		{"kkk-rec 2\n", .Bad_Length},
		{"kkk-rec 2\nlength x\n", .Bad_Length},
		{"kkk-rec 2\nlength -3\n", .Bad_Length},
		{"kkk-rec 2\nlength 10\n0 P3 f\n", .Bad_Line},
		{"kkk-rec 2\nlength 10\n0 P1 zz\n", .Bad_Line},
		{"kkk-rec 2\nlength 10\nx P1 f\n", .Bad_Line},
		{"kkk-rec 2\nlength 10\n0 P1\n", .Bad_Line},
		{"kkk-rec 2\nlength 10\n0 P1 f extra\n", .Bad_Line},
		{"kkk-rec 2\nlength 10\n5 P1 f\n4 P1 n\n", .Bad_Order},
		{"kkk-rec 2\nlength 10\n10 P1 f\n", .Bad_Order},
		{"kkk-rec 2\nlength 0\n0 P1 f\n", .Bad_Order},
	}
	r := new(replay.Recording)
	defer free(r)
	for c in cases {
		testing.expect_value(t, replay.from_text(c.text, r), c.want)
		testing.expect_value(t, r.count, 0) // a failed parse leaves nothing behind
		testing.expect_value(t, r.length, 0)
	}
}

@(test)
test_poison_text_too_many_commands :: proc(t: ^testing.T) {
	sb: strings.Builder
	strings.builder_init(&sb)
	defer strings.builder_destroy(&sb)
	strings.write_string(&sb, "kkk-rec 2\nlength 100000\n")
	for i in 0 ..< replay.MAX_COMMANDS + 1 {
		strings.write_string(&sb, i % 2 == 0 ? "0 P1 f\n" : "0 P1 n\n")
	}
	r := new(replay.Recording)
	defer free(r)
	testing.expect_value(t, replay.from_text(strings.to_string(sb), r), replay.Parse_Error.Too_Many)
}

@(test)
test_chaos_file_roundtrip_through_disk :: proc(t: ^testing.T) {
	a := new(replay.Recording)
	b := new(replay.Recording)
	defer free(a)
	defer free(b)
	stream := make_stream(1800, 0xD15C, true)
	defer delete(stream)
	record_all(a, stream[:])
	path := "build/replay_test_tmp/roundtrip.kkkrec"
	testing.expect(t, replay.save(a, path))
	testing.expect_value(t, replay.load(path, b), replay.Parse_Error.None)
	testing.expect_value(t, b.count, a.count)
	testing.expect_value(t, b.length, a.length)
	played := play_all(b)
	defer delete(played)
	live := run_hashes(stream[:])
	again := run_hashes(played[:])
	defer delete(live)
	defer delete(again)
	testing.expect(t, len(live) == len(again) && live[len(live) - 1] == again[len(again) - 1])
	testing.expect_value(t, replay.load("build/replay_test_tmp/does_not_exist.kkkrec", b), replay.Parse_Error.Bad_Header)
	testing.expect_value(t, b.count, 0)
}
