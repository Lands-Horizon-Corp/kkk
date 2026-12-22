package sim

// 16.16 fixed-point math. Deterministic on every platform: integer-only,
// round toward zero, saturating (never wraps). See docs/systems/sim.md.

Fixed :: distinct i32

FIXED_SHIFT :: 16
FIXED_ONE :: Fixed(1 << FIXED_SHIFT)
FIXED_MAX :: Fixed(max(i32))
FIXED_MIN :: Fixed(min(i32))

// Ground-plane vector: x = camera-right, z = into the screen (see sim.md).
Vec2 :: struct {
	x, z: Fixed,
}

fixed_sat :: proc "contextless" (v: i64) -> Fixed {
	if v > i64(max(i32)) {return FIXED_MAX}
	if v < i64(min(i32)) {return FIXED_MIN}
	return Fixed(v)
}

fixed_from_int :: proc "contextless" (i: i32) -> Fixed {
	return fixed_sat(i64(i) << FIXED_SHIFT)
}

// Floors (toward negative infinity).
fixed_to_int :: proc "contextless" (a: Fixed) -> i32 {
	return i32(i32(a) >> FIXED_SHIFT)
}

fixed_mul :: proc "contextless" (a, b: Fixed) -> Fixed {
	p := i64(a) * i64(b)
	return fixed_sat(p / (1 << FIXED_SHIFT)) // i64 division truncates toward zero
}

fixed_div :: proc "contextless" (a, b: Fixed) -> Fixed {
	if b == 0 {
		if a > 0 {return FIXED_MAX}
		if a < 0 {return FIXED_MIN}
		return 0
	}
	return fixed_sat((i64(a) << FIXED_SHIFT) / i64(b))
}

fixed_neg :: proc "contextless" (a: Fixed) -> Fixed {
	return fixed_sat(-i64(a))
}

fixed_abs :: proc "contextless" (a: Fixed) -> Fixed {
	return a < 0 ? fixed_neg(a) : a
}

fixed_clamp :: proc "contextless" (a, lo, hi: Fixed) -> Fixed {
	return min(max(a, lo), hi)
}

// Floor integer square root of an unsigned 64-bit value.
isqrt :: proc "contextless" (n: u64) -> u64 {
	x := n
	res: u64 = 0
	bit: u64 = 1 << 62
	for bit > x {
		bit >>= 2
	}
	for bit != 0 {
		if x >= res + bit {
			x -= res + bit
			res = (res >> 1) + bit
		} else {
			res >>= 1
		}
		bit >>= 2
	}
	return res
}

vec2_add :: proc "contextless" (a, b: Vec2) -> Vec2 {
	return {fixed_sat(i64(a.x) + i64(b.x)), fixed_sat(i64(a.z) + i64(b.z))}
}

vec2_sub :: proc "contextless" (a, b: Vec2) -> Vec2 {
	return {fixed_sat(i64(a.x) - i64(b.x)), fixed_sat(i64(a.z) - i64(b.z))}
}

vec2_neg :: proc "contextless" (a: Vec2) -> Vec2 {
	return {fixed_neg(a.x), fixed_neg(a.z)}
}

vec2_scale :: proc "contextless" (a: Vec2, s: Fixed) -> Vec2 {
	return {fixed_mul(a.x, s), fixed_mul(a.z, s)}
}

// Counter-clockwise 90 degrees in the (x, z) plane: (x, z) -> (-z, x).
vec2_perp :: proc "contextless" (a: Vec2) -> Vec2 {
	return {fixed_neg(a.z), a.x}
}

// Saturates to FIXED_MAX for vectors longer than ~32768.
vec2_length :: proc "contextless" (v: Vec2) -> Fixed {
	x := i64(v.x)
	z := i64(v.z)
	r := isqrt(u64(x * x) + u64(z * z)) // raw length: sqrt(raw^2) is raw
	return r > u64(max(i32)) ? FIXED_MAX : Fixed(r)
}

// Zero vector -> zero vector. Components are in [-1, 1].
vec2_normalize :: proc "contextless" (v: Vec2) -> Vec2 {
	l := vec2_length(v)
	if l == 0 {return {}}
	return {fixed_div(v.x, l), fixed_div(v.z, l)}
}
