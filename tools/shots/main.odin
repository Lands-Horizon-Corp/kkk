// Dev tooling (not game code): HEADLESS SCREENSHOTS of the procedural rig (ADR 0021). Runs the real sim from a script, draws
// the poses with the software rasterizer of src/shots (no window, no GPU) and writes a contact sheet PNG + a text sidecar.
// Usage: see `shots --help` or docs/systems/shots.md.  make shots ARGS="--preset walk_f --view side"
package shots_tool

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "game:replay"
import "game:shots"

USAGE :: `shots - headless screenshots of the rig (software rasterizer, no window, no GPU)

  shots [script.kkkrec] [--preset NAME] [--p1 "SCRIPT"] [--p2 "SCRIPT"]
        [--frames 0,5,10 | --every N --count M [--start S]]
        [--view side|top|front|three] [--cam mid|follow|fixed] [--scale N] [--cols N]
        [--volumes] [--raw] [--corner] [--dist METRES] [--out build/shots/name.png]
        [--from-recording FILE.kkkrec] [--name NAME]   (same as the positional file; --start F --every 1 --count N = a window of a recording, ADR 0030)
  shots --list

  SCRIPT lines are separated by ';': "<frame> [P1|P2] <notation>", e.g. --p1 "0 f;2 n;4 f;7 n". A .kkkrec file drives both pads.
  --raw      draw anim.pose_for (the pure pose) instead of anim.blend_pose (what the game draws)
  --corner   P2 stands against the +x arena wall (needs --dist)
  --volumes  outline hurt (green) and live hit (red) volumes
  --dist     start spacing in metres (default: the game's 4 m)
  --cam      mid = fixed axes, centre follows the fighters (default); follow = axes follow their line; fixed = one centre
`

fail :: proc(msg: string) -> ! {
	fmt.eprintfln("shots: %s", msg)
	os.exit(2)
}

parse_ints :: proc(s: string) -> [dynamic]int {
	out: [dynamic]int
	for part in strings.split(s, ",", context.temp_allocator) {
		v, ok := strconv.parse_int(strings.trim_space(part))
		if !ok || v < 0 {fail(fmt.tprintf("bad frame number '%s'", part))}
		append(&out, v)
	}
	return out
}

main :: proc() {
	args := os.args[1:]
	file, preset_name, p1_s, p2_s, out_path, frames_s, name_s: string
	view_s, cam_s := "side", "mid"
	every, count, start, scale, cols := 0, 0, 0, 1, 0
	dist: f32 = -1
	volumes, raw, have_volumes := false, false, false
	corner, have_corner := false, false
	i := 0
	next :: proc(args: []string, i: ^int, flag: string) -> string {
		i^ += 1
		if i^ >= len(args) {fail(fmt.tprintf("%s needs a value", flag))}
		return args[i^]
	}
	num :: proc(s, flag: string) -> int {
		v, ok := strconv.parse_int(s)
		if !ok || v < 0 {fail(fmt.tprintf("%s needs a number, got '%s'", flag, s))}
		return v
	}
	for i < len(args) {
		a := args[i]
		switch a {
		case "--help", "-h":
			fmt.print(USAGE)
			return
		case "--list":
			for p in shots.PRESETS {
				fmt.printfln("  %-12s every %-2d count %-2d  %s", p.name, p.every, p.count, p.note)
			}
			return
		case "--preset":
			preset_name = next(args, &i, a)
		case "--from-recording":
			file = next(args, &i, a)
		case "--name":
			name_s = next(args, &i, a)
		case "--p1":
			p1_s = next(args, &i, a)
		case "--p2":
			p2_s = next(args, &i, a)
		case "--frames":
			frames_s = next(args, &i, a)
		case "--every":
			every = num(next(args, &i, a), a)
		case "--count":
			count = num(next(args, &i, a), a)
		case "--start":
			start = num(next(args, &i, a), a)
		case "--view":
			view_s = next(args, &i, a)
		case "--cam":
			cam_s = next(args, &i, a)
		case "--scale":
			scale = max(num(next(args, &i, a), a), 1)
		case "--cols":
			cols = num(next(args, &i, a), a)
		case "--dist":
			v, ok := strconv.parse_f32(next(args, &i, a))
			if !ok {fail("--dist needs a number")}
			dist = v
		case "--out":
			out_path = next(args, &i, a)
		case "--volumes":
			volumes, have_volumes = true, true
		case "--raw":
			raw = true
		case "--corner":
			corner, have_corner = true, true
		case:
			if strings.has_prefix(a, "--") {fail(fmt.tprintf("unknown option %s (see --help)", a))}
			file = a
		}
		i += 1
	}

	// defaults from the preset
	if preset_name != "" {
		p, ok := shots.find_preset(preset_name)
		if !ok {fail(fmt.tprintf("unknown preset '%s' (shots --list)", preset_name))}
		if p1_s == "" {p1_s = p.p1}
		if p2_s == "" {p2_s = p.p2}
		if every == 0 {every = p.every}
		if count == 0 {count = p.count}
		if dist < 0 {dist = p.dist}
		if !have_volumes {volumes = p.volumes}
		if !have_corner {corner = p.corner}
	}
	if file == "" && preset_name == "" && p1_s == "" && p2_s == "" {fail("give a .kkkrec file, --preset or --p1/--p2 (see --help)")}
	if dist < 0 {dist = 0}

	// frame list
	frames: [dynamic]int
	if frames_s != "" {
		frames = parse_ints(frames_s)
	} else {
		if every == 0 {every = 5}
		if count == 0 {count = 8}
		for k in 0 ..< count {append(&frames, start + k * every)}
	}
	last := 0
	for f in frames {last = max(last, f)}
	if last > 20000 {fail("frame numbers above 20000 are not supported")}

	// inputs
	rec1, rec2: ^replay.Recording
	name: string
	if file != "" {
		rec1 = new(replay.Recording)
		if e := replay.load(file, rec1); e != .None {fail(fmt.tprintf("cannot load %s: %v", file, e))}
		rec2 = rec1
		base := file
		if j := strings.last_index_byte(base, '/'); j >= 0 {base = base[j + 1:]}
		if j := strings.last_index_byte(base, '.'); j > 0 {base = base[:j]}
		name = base
		if name_s != "" {name = name_s}
	} else {
		ok1, ok2: bool
		length := u32(last + 1)
		rec1, ok1 = shots.script_recording(p1_s, 0, length)
		rec2, ok2 = shots.script_recording(p2_s, 1, length)
		if !ok1 {fail("--p1 script did not parse (or a frame is past the last requested frame)")}
		if !ok2 {fail("--p2 script did not parse (or a frame is past the last requested frame)")}
		name = preset_name != "" ? preset_name : "custom"
	}

	cfg := shots.Sheet_Config {
		scale   = scale,
		cols    = cols,
		volumes = volumes,
	}
	switch view_s {
	case "side":
		cfg.kind = .Side
	case "top":
		cfg.kind = .Top
	case "front":
		cfg.kind = .Front
	case "three":
		cfg.kind = .Three
	case:
		fail(fmt.tprintf("unknown view '%s' (side|top|front|three)", view_s))
	}
	switch cam_s {
	case "mid":
		cfg.cam = .Mid
	case "follow":
		cfg.cam = .Follow
	case "fixed":
		cfg.cam = .Fixed
	case:
		fail(fmt.tprintf("unknown cam '%s' (mid|follow|fixed)", cam_s))
	}

	all := shots.capture(rec1, rec2, last, dist, raw, corner)
	panels := make([dynamic]shots.Snapshot, 0, len(frames))
	for f in frames {append(&panels, all[f])}
	canvas, lay := shots.render_sheet(cfg, panels[:])

	if out_path == "" {out_path = fmt.tprintf("build/shots/%s_%s.png", name, view_s)}
	if !shots.png_write(out_path, canvas.w, canvas.h, canvas.pix) {fail(fmt.tprintf("cannot write %s", out_path))}
	txt_path := strings.concatenate({strings.trim_suffix(out_path, ".png"), ".txt"})
	title := fmt.tprintf("%s view=%s cam=%s raw=%v dist=%v frames=%v", name, view_s, cam_s, raw, dist, frames[:])
	if os.write_entire_file(txt_path, transmute([]u8)shots.sidecar(panels[:], title)) != nil {fail(fmt.tprintf("cannot write %s", txt_path))}
	fmt.printfln("%s  %dx%d  %d panels (%d x %d of %dx%d)", out_path, canvas.w, canvas.h, len(panels), lay.cols, lay.rows, lay.pw, lay.ph)
	fmt.printfln("%s", txt_path)
}
