// Dev tooling (not game code): plays a .kkkrec headless through game:replay + sim.step and prints the same
// lines the real game prints for -play=<path> (ADR 0029), so scripts/realloop_check.py can compare them.
//   bin/replayhash <path.kkkrec>
package replayhash

import "core:fmt"
import "core:os"
import "game:replay"
import "game:sim"

HASH_EVERY :: 300

main :: proc() {
	if len(os.args) < 2 {
		fmt.eprintln("usage: replayhash <path.kkkrec>")
		os.exit(2)
	}
	rec := new(replay.Recording)
	if err := replay.load(os.args[1], rec); err != .None {
		fmt.eprintln("could not load", os.args[1], err)
		os.exit(2)
	}
	g := new(sim.Game_State)
	sim.init(g)
	sim.reset_match(g) // the real game starts a replay through reset_match (fresh_start)
	p := replay.player_start(rec)
	for {
		inp, ok := replay.player_next(&p)
		if !ok {
			break
		}
		sim.step(g, inp)
		if p.frame % HASH_EVERY == 0 {
			fmt.printfln("HASH %d 0x%016x", p.frame, sim.state_hash(g))
		}
	}
	fmt.printfln("FINAL frame=%d hash=0x%016x", p.frame, sim.state_hash(g))
}
