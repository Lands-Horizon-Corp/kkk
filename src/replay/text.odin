package replay

// Text form of a Recording (human-readable, diffable, hand-editable, usable as moveset input):
//
//   kkk-rec 2
//   length 600
//   0 P1 d/f+2
//   14 P1 n
//   # comments and blank lines are ignored
//
// One line per Command: `<frame> P1|P2 <notation>`. Frames are non-decreasing and < length.

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"

Parse_Error :: enum {
	None,
	Bad_Header, // first line is not `kkk-rec <n>`
	Old_Version, // `kkk-rec 1`: raw-pad recording from before ADR 0018, rejected (not migrated)
	Bad_Length, // second line is not `length <n>`
	Bad_Line, // a command line is malformed (frame, player or notation)
	Bad_Order, // frames go backwards or reach/pass length
	Too_Many, // more than MAX_COMMANDS lines
}

to_text :: proc(r: ^Recording, sb: ^strings.Builder) {
	fmt.sbprintfln(sb, "kkk-rec %d", FORMAT_VERSION)
	fmt.sbprintfln(sb, "length %d", r.length)
	for i in 0 ..< r.count {
		c := r.cmds[i]
		n := format_input(c.input, int(c.player))
		fmt.sbprintfln(sb, "%d P%d %s", c.frame, int(c.player) + 1, notation_string(&n))
	}
}

@(private)
next_token :: proc(s: ^string) -> string {
	i := 0
	for i < len(s) && s[i] == ' ' {i += 1}
	j := i
	for j < len(s) && s[j] != ' ' {j += 1}
	tok := s[i:j]
	s^ = s[j:]
	return tok
}

// Replaces r with the recording in text. On error r is left reset (empty).
from_text :: proc(text: string, r: ^Recording) -> Parse_Error {
	recording_reset(r)
	rest := text
	have_header, have_length := false, false
	for raw in strings.split_lines_iterator(&rest) {
		line := strings.trim_space(raw)
		if len(line) == 0 || line[0] == '#' {
			continue
		}
		if !have_header {
			l := line
			if next_token(&l) != "kkk-rec" {return fail(r, .Bad_Header)}
			v, ok := strconv.parse_int(next_token(&l))
			if !ok || len(strings.trim_space(l)) != 0 {return fail(r, .Bad_Header)}
			if v == 1 {return fail(r, .Old_Version)}
			if v != FORMAT_VERSION {return fail(r, .Bad_Header)}
			have_header = true
			continue
		}
		if !have_length {
			l := line
			if next_token(&l) != "length" {return fail(r, .Bad_Length)}
			v, ok := strconv.parse_u64(next_token(&l))
			if !ok || v > 0xFFFF_FFFF || len(strings.trim_space(l)) != 0 {return fail(r, .Bad_Length)}
			r.length = u32(v)
			have_length = true
			continue
		}
		l := line
		frame, f_ok := strconv.parse_u64(next_token(&l))
		ptok := next_token(&l)
		ntok := next_token(&l)
		if !f_ok || (ptok != "P1" && ptok != "P2") || len(ntok) == 0 || len(strings.trim_space(l)) != 0 {
			return fail(r, .Bad_Line)
		}
		player := ptok == "P1" ? 0 : 1
		inp, ok := parse_input(ntok, player)
		if !ok {return fail(r, .Bad_Line)}
		if frame >= u64(r.length) || (r.count > 0 && frame < u64(r.cmds[r.count - 1].frame)) {
			return fail(r, .Bad_Order)
		}
		if r.count >= MAX_COMMANDS {return fail(r, .Too_Many)}
		r.cmds[r.count] = {u32(frame), u8(player), inp}
		r.count += 1
		r.last[player] = inp
	}
	if !have_header {return fail(r, .Bad_Header)}
	if !have_length {return fail(r, .Bad_Length)}
	return .None
}

@(private)
fail :: proc(r: ^Recording, e: Parse_Error) -> Parse_Error {
	recording_reset(r)
	return e
}

// Writes the recording to `path` (creates the parent folders).
save :: proc(r: ^Recording, path: string) -> bool {
	sb: strings.Builder
	strings.builder_init(&sb)
	defer strings.builder_destroy(&sb)
	to_text(r, &sb)
	if i := strings.last_index_byte(path, '/'); i > 0 {
		os.make_directory_all(path[:i])
	}
	return os.write_entire_file(path, strings.to_string(sb)) == nil
}

load :: proc(path: string, r: ^Recording) -> Parse_Error {
	data, err := os.read_entire_file(path, context.allocator)
	if err != nil {
		recording_reset(r)
		return .Bad_Header
	}
	defer delete(data)
	return from_text(string(data), r)
}
