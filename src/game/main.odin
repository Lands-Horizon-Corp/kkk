package game

import "core:fmt"
import "../sim"

hash_state :: proc(s: ^sim.Game_State) -> u64 {
	h := u64(0xcbf29ce484222325)
	for b in ([^]byte)(s)[:size_of(sim.Game_State)] {
		h = (h ~ u64(b)) * 0x100000001b3
	}
	return h
}

main :: proc() {
	state: sim.Game_State
	sim.init(&state)
	for frame in 0 ..< 60 {
		in0: sim.Input = {.Right} if frame < 30 else {.Up}
		sim.step(&state, {in0, {.Left}})
	}
	fmt.printfln("frame=%d hash=%016x", state.frame, hash_state(&state))
	for f, i in state.fighters {
		fmt.printfln("p%d x=%d y=%d state=%v facing=%v", i, sim.fixed_to_int(f.pos_x), sim.fixed_to_int(f.pos_y), f.state, f.facing)
	}
}
