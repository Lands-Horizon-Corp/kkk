package main

import "base:runtime"
import "core:fmt"
import "core:mem"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:thread"
import "core:time"
import sapp "sokol:app"
import slog "sokol:log"
import stm "sokol:time"

import "pace"
import "render"
import "replay"
import "sim"

SIM_DT :: 1.0 / 60.0
MAX_FRAME_DT :: 0.1

App :: struct {
	game:        sim.Game_State,
	prev:        sim.Game_State,
	acc:         f64,
	last_ticks:  u64,
	keys:        [512]bool, // current down state, indexed by sapp.Keycode
	latch:       [512]bool, // pressed since the last sim tick (so quick taps are not lost)
	dbg:         render.Debug,
	rec:         replay.Recording, // F6 records into it, F7 plays it back (ADR 0016)
	rec_player:  replay.Player,
	rec_mode:    render.Rec_Mode,
	max_frames:  int, // 0 = run until quit
	frames:      int,
	quit_called: bool,
	play_path:   string, // -play=<path.kkkrec>: replay it at start, print HASH / FINAL, quit (ADR 0029)
	seconds:     int, // -seconds=N: wall-clock watchdog, exits the process even if frame callbacks stop
}

app: App
app_ctx: runtime.Context
track: mem.Tracking_Allocator
tracking: bool
cleaned: bool

P1_KEYS :: [sim.Button]sapp.Keycode {
	.Up = .W, .Down = .S, .Left = .A, .Right = .D,
	.B1 = .U, .B2 = .I, .B3 = .J, .B4 = .K,
}
P2_KEYS :: [sim.Button]sapp.Keycode {
	.Up = .UP, .Down = .DOWN, .Left = .LEFT, .Right = .RIGHT,
	.B1 = .KP_7, .B2 = .KP_8, .B3 = .KP_4, .B4 = .KP_5,
}

key_index :: proc(k: sapp.Keycode) -> (int, bool) {
	i := int(k)
	return i, i >= 0 && i < len(app.keys)
}

sample_input :: proc(map_: [sim.Button]sapp.Keycode) -> (inp: sim.Input) {
	for key, btn in map_ {
		i, ok := key_index(key)
		if ok && (app.keys[i] || app.latch[i]) {
			inp += {btn}
		}
	}
	return
}

init_cb :: proc "c" () {
	context = app_ctx
	stm.setup()
	render.setup()
	sim.init(&app.game)
	reset_interp()
	app.dbg.labels = true // F5 toggles the on-screen state labels
	app.dbg.low_latency = true // competitive default; F2 toggles SMOOTH
	app.last_ticks = stm.now()
	if len(app.play_path) > 0 {
		auto_play()
	}
}

frame_cb :: proc "c" () {
	context = app_ctx

	now := stm.now()
	was_clamped := stm.sec(stm.diff(now, app.last_ticks)) > MAX_FRAME_DT
	dt := min(stm.sec(stm.diff(now, app.last_ticks)), MAX_FRAME_DT)
	app.last_ticks = now
	app.acc += dt

	ticks := 0
	for app.acc >= SIM_DT {
		if len(app.play_path) > 0 && (app.rec_mode != .Playing || app.rec_player.frame >= app.rec.length) {
			finish_play() // the recording ended: no extra step with an empty pad
			break
		}
		inputs := [2]sim.Input{sample_input(P1_KEYS), sample_input(P2_KEYS)}
		app.latch = {}
		inputs = record_or_play(inputs)
		app.prev = app.game
		sim.step(&app.game, inputs)
		render.debug_record(&app.dbg, &app.prev, &app.game, inputs)
		app.acc -= SIM_DT
		ticks += 1
		if len(app.play_path) > 0 && app.rec_player.frame % 300 == 0 {
			fmt.printfln("HASH %d 0x%016x", app.rec_player.frame, sim.state_hash(&app.game))
		}
	}
	pace.record(&app.dbg.pace, dt, ticks, was_clamped)
	app.dbg.rec = {
		mode   = app.rec_mode,
		frames = app.rec_mode == .Playing ? app.rec_player.frame : app.rec.length,
		total  = app.rec.length,
		cmds   = app.rec.count,
	}

	render.draw(&app.game, &app.prev, f32(app.acc / SIM_DT), &app.dbg)

	free_all(context.temp_allocator)

	app.frames += 1
	if app.max_frames > 0 && app.frames >= app.max_frames && !app.quit_called {
		app.quit_called = true
		if len(app.play_path) > 0 {
			finish_play()
		}
		sapp.request_quit()
	}
}

// -play: the same path as F7 (reset, player_start), fixed-step by frame_cb like a live match.
auto_play :: proc() {
	if err := replay.load(app.play_path, &app.rec); err != .None {
		fmt.eprintln("could not load", app.play_path, err)
		os.exit(2)
	}
	start_playback()
	start_watchdog(int(app.rec.length) / 60 * 3 + 10) // generous: the replay needs length / 60 s
}

// One machine-readable line; scripts/realloop_check.py compares it with tools/replayhash.
finish_play :: proc() {
	if len(app.play_path) == 0 {
		return
	}
	fmt.printfln("FINAL frame=%d hash=0x%016x", app.rec_player.frame, sim.state_hash(&app.game))
	app.play_path = ""
	app.quit_called = true
	sapp.request_quit()
}

// sokol may stop calling frame_cb when the window is hidden or occluded (macOS), so a frame-count quit would
// never fire. This thread does not depend on the display link: after `secs` it ends the process.
start_watchdog :: proc(secs: int) {
	if app.seconds > 0 {
		return // an explicit -seconds= already armed it
	}
	app.seconds = secs
	context.allocator = runtime.default_allocator() // the thread lives until exit: keep it out of the leak report
	thread.run_with_poly_data(secs, proc(secs: int) {
		time.sleep(time.Duration(secs) * time.Second)
		fmt.eprintfln("WATCHDOG: no clean quit after %d s (frame callbacks stopped?)", secs)
		os.exit(3)
	})
}

// ADR 0016. While PLAYING the keyboard is ignored and the recorded commands drive both pads; while
// RECORDING the pads are the live ones and every change is appended as a Command.
record_or_play :: proc(live: [2]sim.Input) -> [2]sim.Input {
	switch app.rec_mode {
	case .Off:
		return live
	case .Recording:
		if !replay.record_frame(&app.rec, live) {
			stop_recording() // buffer full: keep what was captured
		}
		return live
	case .Playing:
		inp, ok := replay.player_next(&app.rec_player)
		if !ok {
			app.rec_mode = .Off
			return {}
		}
		return inp
	}
	return live
}

RECORDING_PATH :: "recordings/last.kkkrec"

fresh_start :: proc() {
	sim.reset_match(&app.game)
	reset_interp()
	render.reset_effects(&app.dbg)
}

start_recording :: proc() {
	replay.recording_reset(&app.rec)
	fresh_start() // a replay always begins from the reset state
	app.rec_mode = .Recording
}

stop_recording :: proc() {
	app.rec_mode = .Off
	if !replay.save(&app.rec, RECORDING_PATH) {
		fmt.eprintln("could not write", RECORDING_PATH)
	}
}

start_playback :: proc() {
	if app.rec.length == 0 { // nothing recorded this run: try the last saved one
		if replay.load(RECORDING_PATH, &app.rec) != .None {
			return
		}
	}
	fresh_start()
	app.rec_player = replay.player_start(&app.rec)
	app.rec_mode = .Playing
}

// F6 = record / stop+save, F7 = play the recording / stop playing (recordings/last.kkkrec).
rec_key :: proc(code: sapp.Keycode) {
	#partial switch code {
	case .F6:
		switch app.rec_mode {
		case .Off:
			start_recording()
		case .Recording:
			stop_recording()
		case .Playing:
			app.rec_mode = .Off
		}
	case .F7:
		switch app.rec_mode {
		case .Off:
			start_playback()
		case .Playing:
			app.rec_mode = .Off
		case .Recording:
			stop_recording()
			start_playback()
		}
	}
}

event_cb :: proc "c" (e: ^sapp.Event) {
	context = app_ctx
	#partial switch e.type {
	case .KEY_DOWN:
		if e.key_code == .ESCAPE {
			sapp.request_quit()
			return
		}
		if e.key_code == .F1 && !e.key_repeat {
			app.dbg.show = !app.dbg.show
		}
		if e.key_code == .F2 && !e.key_repeat {
			app.dbg.low_latency = !app.dbg.low_latency
		}
		if e.key_code == .F3 && !e.key_repeat {
			app.dbg.capsules = !app.dbg.capsules
		}
		if e.key_code == .F4 && !e.key_repeat {
			app.dbg.trail = !app.dbg.trail
		}
		if e.key_code == .F5 && !e.key_repeat {
			app.dbg.labels = !app.dbg.labels
		}
		if !e.key_repeat {
			debug_key(e.key_code, e.modifiers & sapp.MODIFIER_SHIFT != 0)
			rec_key(e.key_code)
		}
		app.dbg.shift = e.modifiers & sapp.MODIFIER_SHIFT != 0
		// Gameplay keys: the latch keeps one-frame taps alive until the next sim tick. The debug keys
		// above never touch it (a tap of a game key in the same frame as a reset is not lost).
		if i, ok := key_index(e.key_code); ok {
			if !e.key_repeat {
				app.latch[i] = true
			}
			app.keys[i] = true
		}
	case .KEY_UP:
		if i, ok := key_index(e.key_code); ok {
			app.keys[i] = false
		}
	case .UNFOCUSED, .SUSPENDED:
		app.keys = {}
		app.latch = {}
	}
}

// Debug test keys (number row; NOT part of the sim input stream, never recorded for replay):
//   1 = reset both fighters, 2 = reset + target falls FORWARD (face down, head toward the opponent = FDFA),
//   3 = reset + target falls BACKWARD (face up, feet toward the opponent = FUFT),
//   4 = reset + target falls face UP, head TOWARD the opponent (FUFA), 5 = face DOWN, head AWAY (FDFT).
// Target = P1 (the fighter you control; P2 stays idle); Shift held = P2. Handled here, on the key event, so it fires exactly once per press.
debug_key :: proc(code: sapp.Keycode, shift: bool) {
	target := shift ? 1 : 0
	#partial switch code {
	case ._1:
		sim.reset_match(&app.game)
	case ._2:
		sim.reset_match(&app.game)
		sim.force_knockdown(&app.game, target, .FDFA)
	case ._3:
		sim.reset_match(&app.game)
		sim.force_knockdown(&app.game, target, .FUFT)
	case ._4:
		sim.reset_match(&app.game)
		sim.force_knockdown(&app.game, target, .FUFA)
	case ._5:
		sim.reset_match(&app.game)
		sim.force_knockdown(&app.game, target, .FDFT)
	case:
		return
	}
	reset_interp()
	render.reset_effects(&app.dbg)
}

// Call on round reset / future side swap: no interpolation across the discontinuity.
reset_interp :: proc() {
	app.prev = app.game
	app.acc = 0
	render.reset_camera()
}

report_leaks :: proc() {
	if !tracking {
		return
	}
	tracking = false
	for _, leak in track.allocation_map {
		fmt.eprintfln("LEAK: %v bytes at %v", leak.size, leak.location)
	}
	for bad in track.bad_free_array {
		fmt.eprintfln("BAD FREE: %p at %v", bad.memory, bad.location)
	}
	// Never leave a context pointing at the allocator we are about to destroy.
	app_ctx.allocator = runtime.default_allocator()
	context.allocator = runtime.default_allocator()
	mem.tracking_allocator_destroy(&track)
}

cleanup_cb :: proc "c" () {
	context = app_ctx
	if cleaned {
		return
	}
	cleaned = true
	render.shutdown()
	free_all(context.temp_allocator)
	report_leaks()
}

parse_args :: proc() {
	for a in os.args[1:] {
		if strings.has_prefix(a, "-frames=") {
			n, _ := strconv.parse_int(a[len("-frames="):])
			app.max_frames = n
		} else if strings.has_prefix(a, "-play=") {
			app.play_path = a[len("-play="):]
		} else if strings.has_prefix(a, "-seconds=") {
			n, _ := strconv.parse_int(a[len("-seconds="):])
			start_watchdog(n)
		}
	}
}

main :: proc() {
	when ODIN_DEBUG {
		mem.tracking_allocator_init(&track, context.allocator)
		context.allocator = mem.tracking_allocator(&track)
		tracking = true
	}
	parse_args()
	if app.max_frames > 0 {
		start_watchdog(app.max_frames / 60 * 3 + 10) // no-op when -seconds= or -play already armed it
	}
	app_ctx = context

	sapp.run(
		{
			init_cb = init_cb,
			frame_cb = frame_cb,
			cleanup_cb = cleanup_cb,
			event_cb = event_cb,
			width = 1280,
			height = 720,
			high_dpi = true,
			sample_count = 4,
			window_title = "kkk graybox",
			logger = {func = slog.func},
		},
	)
	// not reached on every platform (macOS exits inside sapp.run); cleanup_cb reports first.
	report_leaks()
}
