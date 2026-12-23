// Headless screenshot library (ADR 0021). NOT part of the game: dev tooling, floats allowed, no sokol, no GPU.
// PNG writer (8-bit RGB, filter 0, zlib with STORED deflate blocks, so no compressor is needed) and a tiny
// reader for the same subset (used by the tests and by tools that want to verify a file).
package shots

import "core:os"
import "core:slice"

@(private)
crc_table: [256]u32
@(private)
crc_ready: bool

@(private)
crc_init :: proc() {
	if crc_ready {return}
	for n in 0 ..< 256 {
		c := u32(n)
		for _ in 0 ..< 8 {
			c = (c & 1) != 0 ? 0xEDB88320 ~ (c >> 1) : c >> 1
		}
		crc_table[n] = c
	}
	crc_ready = true
}

crc32 :: proc(data: []u8, seed: u32 = 0) -> u32 {
	crc_init()
	c := ~seed
	for b in data {
		c = crc_table[(c ~ u32(b)) & 0xFF] ~ (c >> 8)
	}
	return ~c
}

adler32 :: proc(data: []u8) -> u32 {
	a, b: u32 = 1, 0
	for d in data {
		a = (a + u32(d)) % 65521
		b = (b + a) % 65521
	}
	return b << 16 | a
}

@(private)
put_be32 :: proc(out: ^[dynamic]u8, v: u32) {
	append(out, u8(v >> 24), u8(v >> 16), u8(v >> 8), u8(v))
}

@(private)
put_chunk :: proc(out: ^[dynamic]u8, kind: string, data: []u8) {
	put_be32(out, u32(len(data)))
	start := len(out)
	append(out, kind)
	append(out, ..data)
	put_be32(out, crc32(out[start:]))
}

// `rgb` = w * h * 3 bytes, row-major from the top. Caller owns the result.
png_encode :: proc(w, h: int, rgb: []u8, allocator := context.allocator) -> []u8 {
	assert(len(rgb) == w * h * 3)
	raw := make([]u8, h * (1 + w * 3), context.temp_allocator)
	for y in 0 ..< h {
		o := y * (1 + w * 3)
		raw[o] = 0
		copy(raw[o + 1:o + 1 + w * 3], rgb[y * w * 3:(y + 1) * w * 3])
	}
	z := make([dynamic]u8, 0, len(raw) + len(raw) / 65535 * 5 + 16, context.temp_allocator)
	append(&z, 0x78, 0x01)
	pos := 0
	for {
		n := min(len(raw) - pos, 65535)
		last := pos + n >= len(raw)
		append(&z, last ? 1 : 0, u8(n), u8(n >> 8), u8(~u16(n)), u8(~u16(n) >> 8))
		append(&z, ..raw[pos:pos + n])
		pos += n
		if last {break}
	}
	put_be32(&z, adler32(raw))

	out := make([dynamic]u8, 0, len(z) + 64, allocator)
	append(&out, 0x89, 'P', 'N', 'G', 0x0D, 0x0A, 0x1A, 0x0A)
	ihdr: [dynamic]u8
	ihdr.allocator = context.temp_allocator
	put_be32(&ihdr, u32(w))
	put_be32(&ihdr, u32(h))
	append(&ihdr, 8, 2, 0, 0, 0) // 8 bit, RGB, deflate, filter method 0, no interlace
	put_chunk(&out, "IHDR", ihdr[:])
	put_chunk(&out, "IDAT", z[:])
	put_chunk(&out, "IEND", nil)
	return out[:]
}

Png_Error :: enum {
	None,
	Bad_Signature,
	Bad_Chunk, // truncated chunk or CRC mismatch
	Bad_Header, // IHDR missing / not 8-bit RGB
	Bad_Zlib, // zlib header, non-stored block, length check or adler32 mismatch
	Bad_Data, // decoded size or a filter byte is wrong
}

be32 :: proc(b: []u8) -> u32 {
	return u32(b[0]) << 24 | u32(b[1]) << 16 | u32(b[2]) << 8 | u32(b[3])
}

// Decodes what png_encode writes (RGB8, stored deflate, filter 0). Verifies every chunk CRC and the adler32.
png_decode :: proc(data: []u8, allocator := context.allocator) -> (w, h: int, rgb: []u8, err: Png_Error) {
	sig := [8]u8{0x89, 'P', 'N', 'G', 0x0D, 0x0A, 0x1A, 0x0A}
	if len(data) < 8 || !slice.equal(data[:8], sig[:]) {return 0, 0, nil, .Bad_Signature}
	pos := 8
	idat := make([dynamic]u8, 0, 1024, context.temp_allocator)
	have_hdr, have_end := false, false
	for pos + 12 <= len(data) {
		n := int(be32(data[pos:]))
		if pos + 12 + n > len(data) {return 0, 0, nil, .Bad_Chunk}
		kind := string(data[pos + 4:pos + 8])
		body := data[pos + 8:pos + 8 + n]
		if be32(data[pos + 8 + n:]) != crc32(data[pos + 4:pos + 8 + n]) {return 0, 0, nil, .Bad_Chunk}
		switch kind {
		case "IHDR":
			if n != 13 || body[8] != 8 || body[9] != 2 || body[10] != 0 || body[11] != 0 || body[12] != 0 {
				return 0, 0, nil, .Bad_Header
			}
			w, h = int(be32(body[0:])), int(be32(body[4:]))
			have_hdr = true
		case "IDAT":
			append(&idat, ..body)
		case "IEND":
			have_end = true
		}
		pos += 12 + n
		if have_end {break}
	}
	if !have_hdr || !have_end || w <= 0 || h <= 0 {return 0, 0, nil, .Bad_Header}
	z := idat[:]
	if len(z) < 6 || z[0] != 0x78 || (u32(z[0]) << 8 | u32(z[1])) % 31 != 0 {return 0, 0, nil, .Bad_Zlib}
	raw := make([dynamic]u8, 0, h * (1 + w * 3), context.temp_allocator)
	zp := 2
	for {
		if zp + 5 > len(z) {return 0, 0, nil, .Bad_Zlib}
		hdr := z[zp]
		n := int(z[zp + 1]) | int(z[zp + 2]) << 8
		nn := int(z[zp + 3]) | int(z[zp + 4]) << 8
		if hdr & 6 != 0 || n != (~nn & 0xFFFF) || zp + 5 + n + 4 > len(z) {return 0, 0, nil, .Bad_Zlib}
		append(&raw, ..z[zp + 5:zp + 5 + n])
		zp += 5 + n
		if hdr & 1 != 0 {break}
	}
	if zp + 4 != len(z) || be32(z[zp:]) != adler32(raw[:]) {return 0, 0, nil, .Bad_Zlib}
	if len(raw) != h * (1 + w * 3) {return 0, 0, nil, .Bad_Data}
	rgb = make([]u8, w * h * 3, allocator)
	for y in 0 ..< h {
		o := y * (1 + w * 3)
		if raw[o] != 0 {
			delete(rgb, allocator)
			return 0, 0, nil, .Bad_Data
		}
		copy(rgb[y * w * 3:(y + 1) * w * 3], raw[o + 1:o + 1 + w * 3])
	}
	return
}

// Writes the PNG (creates the parent folders).
png_write :: proc(path: string, w, h: int, rgb: []u8) -> bool {
	data := png_encode(w, h, rgb)
	defer delete(data)
	for i := len(path) - 1; i > 0; i -= 1 {
		if path[i] == '/' {
			os.make_directory_all(path[:i])
			break
		}
	}
	return os.write_entire_file(path, data) == nil
}
