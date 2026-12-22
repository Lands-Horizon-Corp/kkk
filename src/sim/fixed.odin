package sim

// 16.16 fixed-point. No floats in sim; see ADR 0002.
Fixed :: distinct i32

FIXED_SHIFT :: 16
FIXED_ONE :: Fixed(1 << FIXED_SHIFT)

fixed_from_int :: proc "contextless" (v: i32) -> Fixed {
	return Fixed(v << FIXED_SHIFT)
}

// Truncates toward negative infinity (arithmetic shift).
fixed_to_int :: proc "contextless" (f: Fixed) -> i32 {
	return i32(f) >> FIXED_SHIFT
}

fixed_mul :: proc "contextless" (a, b: Fixed) -> Fixed {
	return Fixed((i64(a) * i64(b)) >> FIXED_SHIFT)
}

// b must be non-zero.
fixed_div :: proc "contextless" (a, b: Fixed) -> Fixed {
	return Fixed((i64(a) << FIXED_SHIFT) / i64(b))
}

fixed_abs :: proc "contextless" (f: Fixed) -> Fixed {
	return -f if f < 0 else f
}

fixed_clamp :: proc "contextless" (f, lo, hi: Fixed) -> Fixed {
	return max(lo, min(f, hi))
}
