package shots

import "core:strings"

// Named scripts so a motion can be asked for by name: `shots --preset walk_f`. Scripts are inline notation lines
// separated by `;` (`<frame> [P1|P2] <notation>`, the player defaults to the script's owner).
Preset :: struct {
	name:    string,
	p1, p2:  string,
	every:   int, // default frame step
	count:   int, // default number of panels
	dist:    f32, // fighter spacing (0 = the game's start position, 4 m)
	volumes: bool, // draw hit / hurt volumes by default
	note:    string,
}

PRESETS := [?]Preset {
	{name = "walk_f", p1 = "0 f", every = 5, count = 12, note = "forward walk"},
	{name = "walk_b", p1 = "0 b", every = 5, count = 12, note = "back walk"},
	{name = "dash", p1 = "0 f;2 n;4 f;7 n", every = 2, count = 12, note = "f,f tap: forward dash"},
	{name = "backdash", p1 = "0 b;2 n;4 b;7 n", every = 2, count = 14, note = "b,b tap: backdash"},
	{name = "run", p1 = "0 f;2 n;4 f", every = 4, count = 12, note = "f,f hold: run"},
	{name = "sidestep", p1 = "0 u;2 n;4 u;7 n", every = 3, count = 12, note = "u,u tap: sidestep into the screen"},
	{name = "sidewalk", p1 = "0 u;2 n;4 u", every = 5, count = 12, note = "u,u hold: sidewalk"},
	{name = "crouch", p1 = "0 d", every = 3, count = 12, note = "crouch and hold"},
	{name = "crouch_walk", p1 = "0 d/f", every = 5, count = 12, note = "d/f held: crouch walk"},
	{name = "crouch_dash", p1 = "0 f;2 n;4 d;6 d/f", every = 3, count = 12, note = "f, n, d, d/f: crouch dash"},
	{name = "jump", p1 = "0 u;3 n", every = 3, count = 16, note = "neutral jump: pre-jump, arc, landing"},
	{name = "jump_f", p1 = "0 u/f;3 n", every = 3, count = 16, note = "forward jump: pre-jump, arc, landing"},
	{name = "guard", p1 = "0 b", p2 = "3 b+2;4 n", every = 3, count = 12, dist = 1.0, volumes = true, note = "P1 holds b (stand guard) against a mid, b+2"},
	{name = "crouch_guard", p1 = "0 d/b", p2 = "3 b+2;4 n", every = 3, count = 12, dist = 1.0, volumes = true, note = "P1 holds d/b (crouch block) against a mid, b+2"},
	{name = "duck_high", p1 = "0 d", p2 = "3 1;4 n", every = 3, count = 12, dist = 1.0, volumes = true, note = "P1 crouches under a high jab (1)"},
	{name = "bt", p2 = "0 u;2 n;4 u", every = 30, count = 12, dist = 1.4, note = "P2 sidewalks round P1 until P1 is back-turned"},
	{name = "hit1", p1 = "4 1;5 n", every = 2, count = 12, dist = 1.3, volumes = true, note = "left jab (1) at close range"},
	{name = "hit2", p1 = "4 2;5 n", every = 2, count = 12, dist = 1.3, volumes = true, note = "right straight (2) at close range"},
	{name = "df1", p1 = "4 d/f+1;5 n", every = 2, count = 12, dist = 1.3, volumes = true, note = "d/f+1"},
	{name = "d1", p1 = "4 d+1;5 n", every = 2, count = 12, dist = 1.3, volumes = true, note = "d+1 crouch mid punch"},
	{name = "db2", p1 = "4 d/b+2;5 n", every = 2, count = 12, dist = 1.3, volumes = true, note = "d/b+2"},
	{name = "string12", p1 = "4 1;5 n;12 2;13 n", every = 3, count = 12, dist = 1.3, volumes = true, note = "the 1,2 string"},
}

find_preset :: proc(name: string) -> (p: Preset, ok: bool) {
	for pr in PRESETS {
		if strings.equal_fold(pr.name, name) {return pr, true}
	}
	return {}, false
}
