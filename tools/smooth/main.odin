// Dev tooling (not game code): frame by frame smoothness audit of the committed recordings (ADR 0030).
// Plays each .kkkrec headless (game:replay + sim.step + anim.blend_pose like the renderer), measures sim and anim, writes
// build/smooth/REPORT.txt (+ one per tick TSV per recording with --dump). Exit code 1 when a hard limit is exceeded.
//   bin/smooth [--dump] [file.kkkrec ...]        make smooth
package smooth_tool

import "core:fmt"
import "core:os"
import "core:slice"
import "core:strconv"
import "core:strings"
import "game:replay"
import "game:sim"
import "game:smooth"

DEFAULT_FILES :: [4]string{"assets/recordings/p1_offence.kkkrec", "assets/recordings/p2_offence.kkkrec", "assets/recordings/mixed_session.kkkrec", "assets/recordings/tour.kkkrec"}
TOP :: 40

Ranked :: struct {
	rec: string,
	s:   smooth.Sample,
}

base_name :: proc(p: string) -> string {
	b := p
	if j := strings.last_index_byte(b, '/'); j >= 0 {b = b[j + 1:]}
	return strings.trim_suffix(b, ".kkkrec")
}

line :: proc(sb: ^strings.Builder, rec: string, s: smooth.Sample) {
	over := smooth.exceeds(s) ? "EXCEED" : "      "
	fmt.sbprintfln(sb, "  %s %-14s f%-5d P%d %-12v <- %-12v atk %-2d sf %-3d value %.4f limit %.4f %s", over, rec, s.frame, s.who + 1, s.st, s.prev, s.atk, s.sf, s.value, s.limit, s.note)
}

main :: proc() {
	files: [dynamic]string
	dump := false
	trace_from, trace_to := -1, -1
	args := os.args[1:]
	for i := 0; i < len(args); i += 1 {
		switch args[i] {
		case "--dump":
			dump = true
		case "--trace": // --trace FROM TO: print body and foot world positions of both fighters for those frames (first file)
			if i + 2 >= len(args) {os.exit(2)}
			trace_from, _ = strconv.parse_int(args[i + 1])
			trace_to, _ = strconv.parse_int(args[i + 2])
			i += 2
		case:
			append(&files, args[i])
		}
	}
	if len(files) == 0 {
		for f in DEFAULT_FILES {append(&files, f)}
	}
	os.make_directory("build")
	os.make_directory("build/smooth")
	results: [dynamic]smooth.Result
	for f in files {
		r, err := smooth.analyze(f, base_name(f))
		if err != .None {
			fmt.eprintln("smooth: cannot load", f)
			os.exit(2)
		}
		append(&results, r)
		if dump {write_dump(&results[len(results) - 1])}
	}
	if trace_from >= 0 {
		r := &results[0]
		for i in trace_from ..= min(trace_to, len(r.ticks) - 1) {
			for w in 0 ..< 2 {
				f, p := &r.ticks[i].f[w], &r.ticks[i].pose[w]
				tv := smooth.local_of(f, p.chest) - smooth.local_of(f, p.pelvis)
				fmt.printfln("torso %.3f,%.3f,%.3f", tv.x, tv.y, tv.z)
				fmt.printfln("f%d P%d %-10v sf%-3d pos %.3f,%.3f y%.3f  planted L%v R%v  footL %.3f,%.3f,%.3f footR %.3f,%.3f,%.3f", i, w + 1, f.state, f.state_frame, smooth.fx(f.pos.x), smooth.fx(f.pos.z), smooth.fx(f.y), p.planted[.L], p.planted[.R], p.foot[.L].x, p.foot[.L].y, p.foot[.L].z, p.foot[.R].x, p.foot[.R].y, p.foot[.R].z)
			}
		}
		return
	}
	sb: strings.Builder
	exceed_total := 0

	fmt.sbprintln(&sb, "SMOOTHNESS REPORT (ADR 0030): committed recordings played headless through game:replay + sim.step + anim.blend_pose")
	fmt.sbprintln(&sb, "frame N = the state after N sim steps (the number `shots --start N` shows). Limits = tests/anim (anim) and ADR 0030 (sim).")
	fmt.sbprintln(&sb, "")
	fmt.sbprintln(&sb, "== 1. SUMMARY PER RECORDING (worst value over every tick / exceedances above the limit) ==")
	for &r in results {
		fmt.sbprintfln(&sb, "\n[%s] %d ticks", r.name, len(r.ticks) - 1)
		for m in smooth.Metric {
			if !smooth.metric_hard(m) {continue}
			n := 0
			for s in r.samples {
				if s.metric == m && smooth.exceeds(s) {n += 1}
			}
			exceed_total += n
			fmt.sbprintfln(&sb, "  %-12v worst %.4f  limit %.4f  exceedances %d", m, r.worst[m], smooth.metric_limit(m), n)
		}
		for m in smooth.Metric {
			if smooth.metric_hard(m) {continue}
			n := 0
			for s in r.samples {
				if s.metric == m {n += 1}
			}
			fmt.sbprintfln(&sb, "  %-12v notes %d (no hard limit)", m, n)
		}
	}

	fmt.sbprintln(&sb, "\n== 2. RANKED: top 40 worst ticks per metric (all recordings) ==")
	for m in smooth.Metric {
		all: [dynamic]Ranked
		for &r in results {
			for s in r.samples {
				if s.metric == m {append(&all, Ranked{r.name, s})}
			}
		}
		slice.stable_sort_by(all[:], proc(a, b: Ranked) -> bool {return a.s.value > b.s.value})
		fmt.sbprintfln(&sb, "\n-- %v (%d samples kept) --", m, len(all))
		for rk, i in all {
			if i >= TOP {break}
			line(&sb, rk.rec, rk.s)
		}
	}

	fmt.sbprintln(&sb, "\n== 3. EXCEEDANCES GROUPED BY (metric, previous state -> state): count and the worst tick ==")
	Group :: struct {
		key:   string,
		n:     int,
		worst: Ranked,
	}
	groups: map[string]Group
	for &r in results {
		for s in r.samples {
			if !smooth.exceeds(s) {continue}
			k := fmt.tprintf("%-11v %v -> %v", s.metric, s.prev, s.st)
			g := groups[k]
			g.key, g.n = k, g.n + 1
			if g.n == 1 || s.value > g.worst.s.value {g.worst = {r.name, s}}
			groups[k] = g
		}
	}
	gl: [dynamic]Group
	for _, g in groups {append(&gl, g)}
	slice.sort_by(gl[:], proc(a, b: Group) -> bool {return a.key < b.key})
	for g in gl {
		fmt.sbprintfln(&sb, "  %-52s x%-4d worst: %s f%d P%d value %.4f limit %.4f sf %d atk %d %s", g.key, g.n, g.worst.rec, g.worst.s.frame, g.worst.s.who + 1, g.worst.s.value, g.worst.s.limit, g.worst.s.sf, g.worst.s.atk, g.worst.s.note)
	}
	if len(gl) == 0 {fmt.sbprintln(&sb, "  none")}

	fmt.sbprintln(&sb, "\n== 4. CADENCE per recording and fighter (ticks) ==")
	for &r in results {
		for who in 0 ..< 2 {
			b := r.budget[who]
			tot := max(b.free + b.startup + b.active + b.recovery + b.stun + b.down + b.other, 1)
			fmt.sbprintfln(&sb, "  %-14s P%d free %d (%.0f%%) attack startup %d active %d recovery %d stun %d (%.0f%%) down/wake %d other movement %d", r.name, who + 1, b.free, 100 * f32(b.free) / f32(tot), b.startup, b.active, b.recovery, b.stun, 100 * f32(b.stun) / f32(tot), b.down, b.other)
		}
	}

	fmt.sbprintln(&sb, "\n== 5. INPUT LATENCY: press -> first live tick vs data startup (per move row, all recordings) ==")
	fmt.sbprintln(&sb, "entry = tick the Attack state began; meas = live - entry + 1 (Tekken numbering, must equal the row startup); press->live counts the press tick as 1.")
	fmt.sbprintln(&sb, "free = the fighter was in a free state on the tick before the entry, buf = it was not (the press was buffered, <= ATTACK_BUFFER_FRAMES 4).")
	Row :: struct {
		n, never, chord_replaced: int,
		meas_min, meas_max:       int,
		fp_min, fp_max, fp_n:     int,
		fp_sum:                   int,
		bp_min, bp_max, bp_n:     int,
		bp_sum:                   int,
		nopress:                  int,
	}
	rows: [sim.ATTACK_ROWS + 1]Row
	for &x in rows {
		x.meas_min, x.fp_min, x.bp_min = 9999, 9999, 9999
	}
	for &r in results {
		for a in r.attacks {
			x := &rows[a.row]
			if a.live < 0 {
				rows[a.entry_row].never += 1
				continue
			}
			x.n += 1
			if a.entry_row != a.row {x.chord_replaced += 1}
			meas := a.live - a.entry + 1
			x.meas_min, x.meas_max = min(x.meas_min, meas), max(x.meas_max, meas)
			if a.press < 0 {
				x.nopress += 1
				continue
			}
			p2l := a.live - a.press + 1
			if a.prev_free {
				x.fp_min, x.fp_max, x.fp_n, x.fp_sum = min(x.fp_min, p2l), max(x.fp_max, p2l), x.fp_n + 1, x.fp_sum + p2l
			} else {
				x.bp_min, x.bp_max, x.bp_n, x.bp_sum = min(x.bp_min, p2l), max(x.bp_max, p2l), x.bp_n + 1, x.bp_sum + p2l
			}
		}
	}
	fmt.sbprintfln(&sb, "  %-3s %-14s %-4s %-7s %-9s %-4s %-26s %-26s %s", "row", "name", "n", "startup", "meas", "chd", "press->live free (n min/avg/max)", "press->live buffered", "flags")
	for x, id in rows {
		if id == 0 || x.n + x.never == 0 {continue}
		row := sim.attack_row(i32(id))
		flags := ""
		if x.n > 0 && (x.meas_min != int(row.startup) || x.meas_max != int(row.startup)) {flags = fmt.tprintf("%s MEAS!=DATA", flags)}
		if x.fp_n > 0 && x.fp_max > int(row.startup) + 2 {flags = fmt.tprintf("%s FREE_DELAY>2", flags)}
		if x.bp_n > 0 && x.bp_max > int(row.startup) + 4 + 2 {flags = fmt.tprintf("%s BUF_DELAY>6", flags)}
		fp, bp := "-", "-"
		if x.fp_n > 0 {fp = fmt.tprintf("%d  %d/%.1f/%d", x.fp_n, x.fp_min, f32(x.fp_sum) / f32(x.fp_n), x.fp_max)}
		if x.bp_n > 0 {bp = fmt.tprintf("%d  %d/%.1f/%d", x.bp_n, x.bp_min, f32(x.bp_sum) / f32(x.bp_n), x.bp_max)}
		meas := x.n > 0 ? fmt.tprintf("%d..%d", x.meas_min, x.meas_max) : "-"
		fmt.sbprintfln(&sb, "  %-3d %-14s %-4d %-7d %-9s %-4d %-26s %-26s %s%s", id, row.name, x.n, row.startup, meas, x.chord_replaced, fp, bp, x.never > 0 ? fmt.tprintf("never live x%d ", x.never) : "", flags)
	}

	fmt.sbprintln(&sb, "\n== 6. STUN EXITS (state after a Hit_Stun / Block_Stun) and FLICKERS (A > B > A within 2 ticks) ==")
	ex: map[sim.Fighter_State]int
	fl: map[[2]sim.Fighter_State]int
	for &r in results {
		for k, v in r.exits {ex[k] += v}
		for k, v in r.flickers {fl[k] += v}
	}
	for st in sim.Fighter_State {
		if ex[st] > 0 {fmt.sbprintfln(&sb, "  stun exit -> %-12v %d", st, ex[st])}
	}
	for a in sim.Fighter_State {
		for b in sim.Fighter_State {
			if fl[{a, b}] > 0 {fmt.sbprintfln(&sb, "  flicker %-12v > %-12v > %-12v x%d", a, b, a, fl[{a, b}])}
		}
	}

	fmt.sbprintln(&sb, "\n== 7. CHORD PROBE (sim only, P1 presses A on tick 5 and B `gap` ticks later; press tick = 1) ==")
	fmt.sbprintln(&sb, "  pair   gap  entry  first-live row            press->live  note")
	pairs := [?][2]sim.Button{{.B1, .B2}, {.B3, .B4}, {.B1, .B3}, {.B2, .B4}, {.B1, .B4}, {.B2, .B3}}
	for pr in pairs {
		for gap in 0 ..= 4 {
			pb := smooth.probe_press(pr[0], pr[1], gap)
			nm := "-"
			if pb.row > 0 {nm = sim.attack_row(pb.row).name}
			note := ""
			if !pb.started {note = "INERT (no Attack state)"}
			fmt.sbprintfln(&sb, "  %v+%v  %-3d  %-5d  %-3d %-18s %-12d %s", pr[0], pr[1], gap, pb.entry, pb.row, nm, pb.live >= 0 ? pb.live - 5 + 1 : -1, note)
		}
	}

	fmt.sbprintfln(&sb, "\nHARD EXCEEDANCES TOTAL: %d", exceed_total)
	out := strings.to_string(sb)
	if os.write_entire_file("build/smooth/REPORT.txt", transmute([]u8)out) != nil {os.exit(2)}
	fmt.printfln("build/smooth/REPORT.txt written, hard exceedances: %d", exceed_total)
	for &r in results {
		fmt.printfln("  %-14s ticks %d  joint %.3f pelvis %.3f lean %.3f slide %.4f step %.3f facing %.3f", r.name, len(r.ticks) - 1, r.worst[.Joint], r.worst[.Pelvis], r.worst[.Lean], r.worst[.Slide], r.worst[.Sim_Step], r.worst[.Facing])
	}
	if exceed_total > 0 {os.exit(1)}
}

write_dump :: proc(r: ^smooth.Result) {
	sb: strings.Builder
	fmt.sbprintln(&sb, "frame\tP1 state\tsf\tatk\tx\tz\ty\tpad\tP2 state\tsf\tatk\tx\tz\ty\tpad")
	for t, i in r.ticks {
		fmt.sbprintf(&sb, "%d", i)
		for w in 0 ..< 2 {
			f := t.f[w]
			n := replay.format_input(t.pad[w], w)
			fmt.sbprintf(&sb, "\t%v\t%d\t%d\t%.3f\t%.3f\t%.3f\t%s", f.state, f.state_frame, f.atk, smooth.fx(f.pos.x), smooth.fx(f.pos.z), smooth.fx(f.y), replay.notation_string(&n))
		}
		fmt.sbprintln(&sb)
	}
	_ = os.write_entire_file(fmt.tprintf("build/smooth/%s.tsv", r.name), transmute([]u8)strings.to_string(sb))
}
