package sim_tests

// CATEGORY 7: SYNC & RACE. Rollback / lockstep readiness: two instances agree every frame, a rollback with
// wrong predictions resimulates to the exact straight-run hash, several threads running sims at once do not
// interfere (no hidden shared mutable state), and a late input correction resimulates correctly.
// Run only these: make test-cat CAT=sync

import "core:fmt"
import "core:testing"
import "core:thread"

SYNC_T :: 360
IN_FLIGHT_STATES :: bit_set[Fighter_State]{.Backdash, .Sidestep, .Dash_F, .Crouch_Block, .Rising, .Guard, .Pre_Jump}

@(test)
test_sync_lockstep_two_instances_3000_frames :: proc(t: ^testing.T) {
	for sd in 0 ..< 3 {
		seed := u64(7000 + sd)
		r := rng_seed(seed)
		fz: [2]Fuzzer
		a, b: Game_State
		init(&a)
		init(&b)
		for i in 0 ..< 3000 {
			in2 := [2]Input{fz_next(&fz[0], &r), fz_next(&fz[1], &r)}
			step(&a, in2)
			step(&b, in2)
			if state_hash(&a) != state_hash(&b) {
				su_fail(t, "lockstep hash mismatch", seed, i, &a)
				return
			}
		}
	}
}

// Real-vs-predicted: save at N, run k frames with a WRONG prediction, restore, resimulate with the real
// inputs; the hash must equal the straight run on EVERY frame.
@(test)
test_sync_rollback_wrong_prediction_resim :: proc(t: ^testing.T) {
	trials := max(FUZZ_ITERS / 200, 100)
	script: [SYNC_T]Step_In
	snaps: [SYNC_T + 1]Game_State
	hashes: [SYNC_T + 1]u64
	in_flight := 0
	changed := 0
	for tr in 0 ..< trials {
		seed := u64(8000 + tr / 10) // 10 rollback trials per script
		if tr % 10 == 0 {
			make_script(script[:], seed)
			s: Game_State
			init(&s)
			snaps[0] = s
			hashes[0] = state_hash(&s)
			for i in 0 ..< SYNC_T {
				step(&s, script[i].inp)
				snaps[i + 1] = s
				hashes[i + 1] = state_hash(&s)
			}
		}
		r := rng_seed(u64(tr) * 31 + 5)
		n := su_below(&r, SYNC_T - 10)
		k := 1 + su_below(&r, 8)
		// the save point sits on a snapshot of the real run; is something in flight there?
		for f in snaps[n].fighters {
			if f.state in IN_FLIGHT_STATES || f.tap_dir != TAP_NONE {
				in_flight += 1
				break
			}
		}
		// speculative run with wrong predictions (repeat last input, or random for variety)
		w := snaps[n]
		wrong_diverged := false
		for j in 0 ..< k {
			pred := [2]Input{script[max(n - 1, 0)].inp[0], script[max(n - 1, 0)].inp[1]}
			if su_chance(&r, 40) {
				pred = {transmute(Input)(u16(su_rand(&r)) & 0xFF), transmute(Input)(u16(su_rand(&r)) & 0xFF)}
			}
			step(&w, pred)
			if state_hash(&w) != hashes[n + j + 1] {wrong_diverged = true}
		}
		if wrong_diverged {changed += 1}
		// rollback: restore the snapshot and resimulate with the real inputs
		w = snaps[n]
		for j in n ..< SYNC_T {
			step(&w, script[j].inp)
			if state_hash(&w) != hashes[j + 1] {
				su_fail(t, fmt.tprintf("rollback at %d (k=%d) diverged at %d", n, k, j + 1), seed, j, &w)
				return
			}
		}
	}
	// the test only means something if the save points are interesting and predictions were really wrong
	testing.expectf(t, in_flight * 4 >= trials, "only %d/%d save points had a move in flight", in_flight, trials)
	testing.expectf(t, changed * 4 >= trials, "only %d/%d wrong predictions changed the state", changed, trials)
}

// Late input: the input of frame t changes after the fact; resim from the snapshot of t equals a fresh run.
@(test)
test_sync_late_input_correction :: proc(t: ^testing.T) {
	script: [SYNC_T]Step_In
	snaps: [SYNC_T + 1]Game_State
	trials := max(FUZZ_ITERS / 300, 60)
	altered := 0
	for tr in 0 ..< trials {
		seed := u64(9500 + tr)
		make_script(script[:], seed)
		r := rng_seed(seed ~ 0x5555)
		s: Game_State
		init(&s)
		snaps[0] = s
		for i in 0 ..< SYNC_T {
			step(&s, script[i].inp)
			snaps[i + 1] = s
		}
		orig := state_hash(&s)
		tt := su_below(&r, SYNC_T - 20)
		// correct the input of frame tt (and sometimes a few after it)
		fixed_script := script
		span := 1 + su_below(&r, 4)
		for j in tt ..< tt + span {
			who := su_below(&r, 2)
			fixed_script[j].inp[who] = transmute(Input)(u16(su_rand(&r)) & 0xFF)
		}
		// reference: fresh run with the corrected inputs
		ref: Game_State
		init(&ref)
		for i in 0 ..< SYNC_T {
			step(&ref, fixed_script[i].inp)
		}
		// rollback resim from the snapshot of frame tt
		res := snaps[tt]
		for i in tt ..< SYNC_T {
			step(&res, fixed_script[i].inp)
		}
		if state_hash(&res) != state_hash(&ref) {
			su_fail(t, fmt.tprintf("late-input resim from %d differs from a fresh run", tt), seed, tt, &res)
			return
		}
		if state_hash(&ref) != orig {altered += 1}
	}
	testing.expectf(t, altered * 4 >= trials, "only %d/%d corrections changed the outcome", altered, trials)
}

// ---- race: several threads each running their own sims at the same time ----
Race_Job :: struct {
	seed:   u64,
	frames: int,
	hash:   u64,
	state:  Game_State,
}

race_run :: proc(job: ^Race_Job) {
	r := rng_seed(job.seed)
	fz: [2]Fuzzer
	init(&job.state)
	for _ in 0 ..< job.frames {
		step(&job.state, {fz_next(&fz[0], &r), fz_next(&fz[1], &r)})
	}
	job.hash = state_hash(&job.state)
}

race_worker :: proc(data: rawptr) {
	jobs := ([^]Race_Job)(data)
	for i in 0 ..< 4 {
		race_run(&jobs[i])
	}
}

@(test)
test_sync_race_concurrent_instances_agree :: proc(t: ^testing.T) {
	THREADS :: 8
	frames := max(FUZZ_ITERS / 3, 5000)
	// sequential reference: 4 distinct seeds
	ref: [4]Race_Job
	for i in 0 ..< 4 {
		ref[i] = Race_Job{seed = u64(31337 + i), frames = frames}
		race_run(&ref[i])
	}
	jobs: [THREADS][4]Race_Job
	threads: [THREADS]^thread.Thread
	for th in 0 ..< THREADS {
		for i in 0 ..< 4 {
			// every thread runs the same 4 scripts, started in a different order of work
			jobs[th][i] = Race_Job{seed = u64(31337 + i), frames = frames}
		}
		threads[th] = thread.create_and_start_with_data(&jobs[th][0], race_worker)
	}
	for th in 0 ..< THREADS {
		thread.join(threads[th])
		thread.destroy(threads[th])
	}
	for th in 0 ..< THREADS {
		for i in 0 ..< 4 {
			testing.expectf(t, jobs[th][i].hash == ref[i].hash && jobs[th][i].state == ref[i].state, "thread %d seed %d: hash %x != sequential %x", th, jobs[th][i].seed, jobs[th][i].hash, ref[i].hash)
		}
	}
}

// Many threads, each with a different seed, same total work as sequential: no cross talk.
@(test)
test_sync_race_distinct_scripts_no_crosstalk :: proc(t: ^testing.T) {
	THREADS :: 6
	frames := max(FUZZ_ITERS / 6, 3000)
	jobs: [THREADS][4]Race_Job
	ref: [THREADS][4]Race_Job
	threads: [THREADS]^thread.Thread
	for th in 0 ..< THREADS {
		for i in 0 ..< 4 {
			jobs[th][i] = Race_Job{seed = u64(500 + th * 10 + i), frames = frames}
			ref[th][i] = jobs[th][i]
			race_run(&ref[th][i])
		}
		threads[th] = thread.create_and_start_with_data(&jobs[th][0], race_worker)
	}
	for th in 0 ..< THREADS {
		thread.join(threads[th])
		thread.destroy(threads[th])
	}
	for th in 0 ..< THREADS {
		for i in 0 ..< 4 {
			testing.expectf(t, jobs[th][i].hash == ref[th][i].hash, "thread %d script %d disagrees with the sequential run", th, i)
		}
	}
}
