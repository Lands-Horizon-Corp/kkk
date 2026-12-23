package sim_tests

// Drives the sim from NOTATION SCRIPTS (the .kkkrec text format of src/replay, ADR 0016), so attack tests read as
// move scripts instead of hand-built Input arrays:
//
//   sc, ok := note_make("2 P1 1\n3 P1 n", "0 P2 b", 60)
//   for note_step(&sc, &s) {}          // or run_notation(&s, p1, p2, 60)
//   note_free(&sc)
//
// Each line is `<frame> P1|P2 <notation>` (`d/f+2`, `1+2`, `f`, `n`). Directions are relative to the fighter (P1 forward =
// Right, P2 forward = Left), so the same line works for both sides. A pad keeps its value until its next line. The two
// scripts are separate recordings, so their lines never have to be merged in frame order. Frames must be below `frames`.

import "core:fmt"
import "game:replay"

Note_Script :: struct {
	recs:   [2]^replay.Recording, // 0 = P1 script, 1 = P2 script
	player: [2]replay.Player,
}

// Parses both scripts (empty string = pad stays neutral). ok = false on a malformed line or a frame >= `frames`.
note_make :: proc(p1, p2: string, frames: int) -> (sc: Note_Script, ok: bool) {
	srcs := [2]string{p1, p2}
	ok = true
	for i in 0 ..< 2 {
		sc.recs[i] = new(replay.Recording)
		text := fmt.tprintf("kkk-rec %d\nlength %d\n%s\n", replay.FORMAT_VERSION, frames, srcs[i])
		if replay.from_text(text, sc.recs[i]) != .None {ok = false}
		sc.player[i] = replay.player_start(sc.recs[i])
	}
	return
}

note_free :: proc(sc: ^Note_Script) {
	for i in 0 ..< 2 {
		free(sc.recs[i])
		sc.recs[i] = nil
	}
}

// One sim step with the next pad values. false once the script is over (nothing was stepped then).
note_step :: proc(sc: ^Note_Script, g: ^Game_State) -> bool {
	a, ok1 := replay.player_next(&sc.player[0])
	b, ok2 := replay.player_next(&sc.player[1])
	if !ok1 || !ok2 {return false}
	step(g, {a[0], b[1]})
	return true
}

// Runs both scripts for `frames` steps on `g`. false if a script did not parse.
run_notation :: proc(g: ^Game_State, p1, p2: string, frames: int) -> bool {
	sc, ok := note_make(p1, p2, frames)
	defer note_free(&sc)
	if !ok {return false}
	for note_step(&sc, g) {}
	return true
}
