package sim

// xorshift32. State lives in Game_State; must never be 0.
RNG_DEFAULT_SEED :: u32(0x2545F491)

rng_next :: proc "contextless" (s: ^Game_State) -> u32 {
	x := s.rng
	x ~= x << 13
	x ~= x >> 17
	x ~= x << 5
	s.rng = x
	return x
}
