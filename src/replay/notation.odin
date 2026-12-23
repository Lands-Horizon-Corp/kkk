package replay

// Tekken notation for one pad value: directions f b u d (relative to the fighter, so P1 forward = Right and
// P2 forward = Left), `n` = neutral, buttons 1 2 3 4 joined with `+`. Examples: `n`, `d/f`, `d/f+2`, `1+2`,
// `u/b+3+4`. Same text the moveset data will use (docs/systems/moveset.md), so recordings can be pasted
// into a move list. A pad with opposing directions held (L+R or U+D, which notation cannot express) is written
// as a raw hex byte `0x1B`. Round trip parse_input(format_input(x)) == normalize(x) for every pad value.

import "game:sim"

Notation :: struct {
	buf: [24]u8,
	n:   int,
}

notation_string :: proc(n: ^Notation) -> string {
	return string(n.buf[:n.n])
}

@(private)
put :: proc "contextless" (n: ^Notation, s: string) {
	for c in transmute([]u8)s {
		n.buf[n.n] = c
		n.n += 1
	}
}

@(private)
fwd_button :: proc "contextless" (player: int) -> sim.Button {
	return player == 0 ? .Right : .Left
}

@(private)
back_button :: proc "contextless" (player: int) -> sim.Button {
	return player == 0 ? .Left : .Right
}

format_input :: proc "contextless" (inp: sim.Input, player: int) -> (n: Notation) {
	v := normalize(inp)
	if (.Left in v && .Right in v) || (.Up in v && .Down in v) {
		put(&n, "0x")
		raw := u8(transmute(u16)v)
		hex := "0123456789ABCDEF"
		put(&n, hex[raw >> 4:(raw >> 4) + 1])
		put(&n, hex[raw & 15:(raw & 15) + 1])
		return
	}
	f := fwd_button(player) in v
	b := back_button(player) in v
	u := .Up in v
	d := .Down in v
	vert: string = u ? "u" : (d ? "d" : "")
	horiz: string = f ? "f" : (b ? "b" : "")
	has_dir := vert != "" || horiz != ""
	if vert != "" {put(&n, vert)}
	if vert != "" && horiz != "" {put(&n, "/")}
	if horiz != "" {put(&n, horiz)}
	first := !has_dir
	names := [4]sim.Button{.B1, .B2, .B3, .B4}
	digits := [4]string{"1", "2", "3", "4"}
	for btn, i in names {
		if btn in v {
			if !first {put(&n, "+")}
			put(&n, digits[i])
			first = false
		}
	}
	if n.n == 0 {put(&n, "n")}
	return
}

// Parses `d/f+2`, `n`, `1+2`, `f`. Direction (optional) first, then buttons, separated by `+`.
// Anything else (empty, unknown token, repeated button, two directions) fails.
parse_input :: proc "contextless" (s: string, player: int) -> (inp: sim.Input, ok: bool) {
	if len(s) == 0 {
		return {}, false
	}
	if len(s) == 4 && s[0] == '0' && s[1] == 'x' { // raw pad byte, exactly 2 upper-case hex digits
		v: u16
		for c in transmute([]u8)s[2:] {
			d: u16
			switch c {
			case '0' ..= '9':
				d = u16(c - '0')
			case 'A' ..= 'F':
				d = u16(c - 'A') + 10
			case:
				return {}, false
			}
			v = v * 16 + d
		}
		return transmute(sim.Input)v, true
	}
	bytes := transmute([]u8)s
	start := 0
	token_i := 0
	for i in 0 ..= len(bytes) {
		if i < len(bytes) && bytes[i] != '+' {
			continue
		}
		tok := s[start:i]
		start = i + 1
		if len(tok) == 0 {
			return {}, false
		}
		if tok == "1" || tok == "2" || tok == "3" || tok == "4" {
			btn: sim.Button = tok == "1" ? .B1 : (tok == "2" ? .B2 : (tok == "3" ? .B3 : .B4))
			if btn in inp {return {}, false}
			inp += {btn}
		} else if token_i == 0 {
			switch tok {
			case "n":
			case "f":
				inp += {fwd_button(player)}
			case "b":
				inp += {back_button(player)}
			case "u":
				inp += {.Up}
			case "d":
				inp += {.Down}
			case "u/f":
				inp += {.Up, fwd_button(player)}
			case "u/b":
				inp += {.Up, back_button(player)}
			case "d/f":
				inp += {.Down, fwd_button(player)}
			case "d/b":
				inp += {.Down, back_button(player)}
			case:
				return {}, false
			}
		} else {
			return {}, false
		}
		token_i += 1
	}
	return inp, true
}
