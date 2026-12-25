# Journal (newest first)

## 2026-12-25 (pushback feel; ADR 0035)

- Sim: eased slide (`ceil(left/3)`, 0.008 .. 0.08 m per step), `Move_Def.push_pct` / `block_split`, attacker slides back on block (60 / 40), wall remainder (50 %) goes to the attacker, switch `PUSHBACK_FEEL`. No `Fighter` field added. String rows keep their old total (100 %), singles 150 %.
- Proof: per-tick dumps on / off for the 900-tick, combat and six realloop scripts (first difference = first slide step or block); switch off reproduces every old golden and realloop hash. Goldens and realloop hashes regenerated.
- Tests: category `pb` (19), exact-distance tests now compare to `push_defender`, xphase driver walks in between moves. Shots: `pb_*` presets, `--corner`.
- Open: jab hit still only 0.15 m (strings have no forward step), wall share 50 % is a punish-floor compromise, play-test the feel.

## 2026-12-25 (Phase 6a: 48-tick ring, Unbufferable, WS / FC attacks; ADR 0034)

- Sim: `input_hist48` (+ queries), `Move_Flag.Unbufferable` with `Fighter.free_mark`, `Move_Def.stance`, rows 54..57 (`WS+1`, `WS+2`, `WS+4`, `FC.d/f+4`), Rising attack (`RISING_ATTACK`). Fighter 292 bytes. Goldens: layout proved by `legacy_hash`, combat golden moves from tick 82 (Rising press no longer lost), proved by ablation.
- Tests: category `p6a` (29), generic tests made stance-aware. Render: WS uppercut path, FC sweep keeps the squat, presets `p6a_*`.
- Next: slice 6b (crouch dash, just frames after the user's ADR). Play-test the Unbufferable WS feel.

## 2026-12-24 (Phase 5 attack verification gate; ADR 0033)

- `make gate` (check, test, framedata, transitions, latency, smooth, realloop, lint, smoke; `FUZZ=1` adds fuzz): one PASS / FAIL table. Generated `framedata.md` (all 53 rows, Jin comparison, punish floor) and `input-latency.md` (per state, pinned to the whole `Fighter_State` enum). New category `p5` (18 tests). No sim change, goldens unchanged.
- Found: the high-crush windows of `d+3` / `d+4` / `d/b+4` / `d+3+4` cover their whole recovery so the i10 jab does not punish them; worse than -14 on block: `f+3` (-16), `d+3+4` (-19). Both listed for Phase 6 tuning. No sim bug found by the trade, dedup, mirror, CH or rollback tests.
- Hitstop stays unbuilt; recommendation: own pass before Phase 8 (ADR 0033). Next: Phase 6 (movement-to-attack hybrids), the 48-tick ring, and a play-test of the 4 / 8 f buffers.

## 2026-12-23 (render polish, ADR 0032)

- Rolls rebuilt as continuous log roll / tumble with per-class limits; shuffle step for shoved stances (skid 0.054 to 0.012); Wake_Stand slide fixed; Hit_Stun 2-tick ease; reserved-chord flash hidden by a 3-tick provisional hold. `make smooth`: 0 hard exceedances.
- Next: a lean-under-0.30 roll needs a longer roll in the sim (Phase 10); Tech_Roll sheet not reachable by shots scripts.

## 2026-12-23 (recording smoothness audit; ADR 0030)

- `src/smooth` + `tools/smooth` (`make smooth`): the 4 committed recordings played headless with the renderer's Blender, every tick measured on sim and anim, ranked report in `build/smooth/REPORT.txt`. First run: 196 hard exceedances (mixed_session only). Fixed render side: signed gait travel (a shoved dash slid its planted foot at twice the body speed), Air_Hit and early-roll feet no longer flagged planted. Accepted with documented limits: Hit_Stun impact snap, roll tumble, Wake_Stand slide, skid of a shoved body. Now 0 exceedances; 3 new anim tests (67 total); `shots --from-recording`.
- Latency: measured startup equals data startup for all rows; chords cost the press gap (0..2 f). Sim, goldens untouched.
- Next: Phase 8 candidates (shuffle step for a shoved fighter, slower roll spin); play-test feel by hand.

## 2026-12-23 (real-loop replay check; ADR 0029)

- `-play=<rec>` in the real game, `tools/replayhash` headless twin, `make realloop`, 4 committed recordings (`assets/recordings`, 2400 / 2400 / 3000 / 4314 frames, all moves, strings, chords, reserved chords, movement, blocking), 3 new replay tests. Real-app and headless hashes are equal for every recording (final and every 300 frames).
- `-frames=900` non-exit: with the window hidden sokol stops calling `frame_cb` (reproduced), a visible background window exits normally. Added the `-seconds=N` watchdog thread (automatic for `-frames` and `-play`). Sim and goldens untouched.
- Next: Phase 5 gate; judge feel and the window look by hand.

## 2026-12-23 (Phase 4 chords; ADR 0028)

- Built chords: `CHORD_WINDOW_FRAMES` 2, rows 48..53 (`1+2`, `f+1+2`, `d/f+1+2`, `b+1+2`, `3+4`, `d+3+4`), a press resolver (`scan_press`, `chord_replace`) that replaces a single in startup without a dead frame and beats string links. Reserved pairs (`1+3` `2+4` `1+4` `2+3`) and stance chords are inert. `d/f+1+2` and `3+4` are Placeholder (Jin has neither); `d+3+4` crush window is Placeholder; `f+1+2` / `d+3+4` model one of two hits; launches are flags only.
- `GOLDEN_COMBAT_HASH` moved (first divergence tick 314, a same-frame reserved `1+3`; ticks 0..313 identical), the other two goldens unchanged.
- Render: two-hand strike, double kick (faster landing), blender ease for Hit_Stun exits (0.24 m pelvis step found by the sweep). All Phase 4 sheets read.
- Next: play-test chord feel (2 f window) and the 1-2 tick Attack state of a late reserved partner; Phase 5 gate.

## 2026-12-23 (crush windows vs shallow poses; ADR 0027)

- Closed the ADR 0026 open item. User decision: lows crush, mids stay vulnerable. Every Low now has a `High_Crush` window measured from the squat pose (head top under the 1.2 m High band): `d+3` 1..44, `d+4` 1..46, `d/b+4` 1..49, `1,3` 6..26, `1,d+3` 6..29, `1,3,4` 1..29, `3,1,4` 6..29, one carry-over frame on `d+3,3` and `1,3,2` (all `Placeholder`, the reference has no crush frames). Link rows needed no new mechanism: `in_high_crush` already reads the link row's own window.
- `d+1`, `d/b+2`, `d/f+1..4` and the graybox `d/b+3` are not crushers and now show a shallow half-squat (`SHALLOW_DUCK` 0.15, head top 1.57 .. 1.72 m); string lows from a stand rise again over their last 10 frames.
- Tests: `tests/anim/squat_test.odin` (5) ties pose == window == sim cylinder on every tick; `tests/sim/sim_suite_crush_test.odin` (7) proves Highs whiff inside and hit outside, mids / lows hit, P1 / P2, real strings, rollback, determinism. Edited tests that encoded the old data are listed in ADR 0027. Goldens unchanged.
- Consequence to confirm in play: a High jab can no longer punish a blocked `d+3` / `d+4` / `d/b+4` (the crushing recovery); the p0 recovery test punishes with `d/f+3` now.
- Next: play-test the long crushing recoveries and the shallow squat; Phase 4 chords.

## 2026-12-23 (cross-phase recheck of Phases 1 to 3; ADR 0026)

- Gap: the combination fuzz had no Phase 3 string. Added 15 families (60 total) to `tests/combo`; trans2 pairs 3 600 x 3 gaps x 2 players, anim pairs 7 200, all pass. New category `xphase` (11 tests): every command from every movement state, 60 seeds x 600 frames of random mixed chains, determinism / mirror / rollback, hit-level matrix of every row, frame-advantage table (doc vs data vs real sim), crossings and mixups. No `src/sim` change, no bug found in the sim (two test-side mistakes fixed along the way: a repeated row is an entry too; a Low-startup move needs the wall pin). Goldens unchanged.
- Sheets: 7 new `seq_xphase_*`; read all 23 `seq_*` sheets plus `p2_df3 p2_f4 p2_d4 p2_db4 p3_db223 p3_314`. No pops. Open design item: `d+1 d/b+2 d/b+4 d/f+3 d/f+4 3,1,4` look crouched but keep the 1.0 m hurt cylinder (only `d+3` / `d+4` have crush, ending before the squat does).
- Next: decide the crouch-hurtbox rule for crouch moves (Phase 6), then Phase 4 chords.

## 2026-12-23 (Tekken crouch pose, render only; ADR 0025)

- Crouch and every `d+` move were a kneeling lunge. New `crouch_spec`: squat, both feet planted wide, knees over the toes (min knee 0.2 m, was 0.05), pelvis 0.285 m, lean 0.6; crouch walk / dash / guard / Rising share it. d+ moves keep the feet planted (hips shift, limb reaches: punch arm 0.5 m extended), `b+3` / `b+4` sway back 0.55 rad, `d+3,3` rises over 8 ticks (pelvis 0.08 m per tick, was 0.15), the Blender eases a big drop into an Attack longer. `src/sim` and goldens untouched.
- Tests: `tests/anim/crouch_test.odin` (6 new); 2 old assertions relaxed because they encoded the kneel (reasons in ADR 0025). Viewed 17 sheets plus the crouch sequences.
- Next: judge the squat in the real renderer (`make run`): stance width, hip height, the d+3 / d+4 sweep.

## 2026-12-23 (Phase 3 strings; ADR 0024)

- Rows 33..47: 15 hand + foot strings and stress chains. `Move_Def.extra: [2]Branch` (3 branches per row), `pick_branch` (direction specificity > `prio` > slot), `branch_gap` (fuzzy-guard / delay data). A hit starter is guaranteed on every branch, block gives a true blockstring at the window start.
- Render: link strike snaps earlier, Low links take the crouch pose; `d+3,3` kneel-to-kick pop reduced (numbers and sheets).
- Tests: category `p3` (25), p0 / p1 / trans2 edited minimally, 2 anim tests; golden hashes unchanged (the three golden tests pass without edit); `make framedata` 0 FAIL; `make transitions` clean. 15 `p3_*` presets read by eye.
- Next: Phase 4 chords. Judge the `p3_*` sheets in the real renderer (`make run`, checklist 8e in combat.md).

## 2026-12-23 (Phase 2 legs; ADR 0023)

- Buttons `3` / `4` built: rows 3, 4 real, ids 20..32 appended (11 singles incl. graybox Absolute at `d/b+3`, 3 leg strings). New data: `track_left/right` (homing), `crush_from/until` (high crush), flags `Crumple_On_CH`, `Forced_Crouch` (stance bits in `block_stance`).
- Goldens: `GOLDEN_HASH_900` and KBD unchanged; `GOLDEN_COMBAT_HASH` -> 0x899389b7efefa058 (first divergence index 561, P2 `b+3` starts a new row), proof in the constant and ADR 0023.
- Tests: category `p2` (40), 13 combo families, anim kick poses and 16 `p2_*` presets; `make framedata` 0 FAIL; `make transitions` clean.
- Next: Phase 3 (per roadmap). Judge the p2 sheets by eye in `build/shots/`; WS+4, CH launch outcomes deferred.

## 2026-12-23 (Phase 0 + 1 integration with movement; ADR 0022)

- `tools/transitions` now audits attacks (attack-in per state x 12 classes, attack-out per row / phase, stun exits, string links): flags LOST PRESS / PHANTOM / BLOCKS ATTACK added; output split into `docs/systems/transitions-attacks.md`.
- Fixed: Run and Guard now start attacks on the press step, stance keys of an attack command are not eaten by guard / crouch cancels, Sidewalk attacks first, `enter_guard` for same-step punish out of a block. `GOLDEN_HASH_900` -> 0x1ca0f1345e2e5078 and `GOLDEN_COMBAT_HASH` -> 0xe9706f5d4a65bb71 with per-frame proof (first diff 207 / 560, ablation identical); KBD golden unchanged.
- Tests: category `trans2` (15, includes combination fuzz: 1024 ordered pairs x 3 gaps x P1/P2, 3000 random triples / quads, 495 attacker x defender sequences, chaos pads), `tests/combo`, anim `combo_test` (2). 601 tests total. Three old tests edited (Guard / Run / Sidewalk no longer attack lockouts).
- Render: Sidewalk reversal ease, rise / foot-gap driven ease length, crouch-dash knee pole (`Spec.leg_fix`). Worst per-tick: joint 0.255 m, pelvis 0.132 m, planted slide 0.0196 m.
- 16 `seq_*` presets, `make sequences` -> `build/shots/` + `SEQUENCES.txt`. NOT seen by a person yet: judge the sheets.
- Next: Phase 2 (kicks). Phase 6: movement tap buffering across attack / stun recovery, early attack cancels from Sidestep / Dash.

## 2026-12-23 (headless screenshots; ADR 0021)

- New `src/shots` (software rasterizer, PNG writer, camera, scene, capture, presets), CLI `tools/shots`, `make shots ARGS=...`, 10 tests in `tests/shots` (in `make check` / `make test`). Script (.kkkrec, inline `--p1` / `--p2`, or one of 22 presets) in, contact sheet PNG + text sidecar out, so the rig can be reviewed without a window. Nothing in sim / anim / render / replay was touched.
- Sample sheets are written to `build/shots/` (gitignored). Not the sokol look: orthographic, no lighting, bone list duplicated from `draw_rig`.
- Next: keep `scene.odin` in step with `draw_rig`; a preset per new move.

## 2026-12-23 (movement animation audit; ADR 0020)

- User: the movement animation does not look right (all areas, plus crouch punches). No window, so the rig was audited headless: `tests/anim/move_harness.odin` runs the real sim with scripted inputs and measures the pose per tick (pops, planted-foot slide, stride vs speed, crouch posture, strike tip). Findings and before / after numbers: ADR 0020 and render.md "Movement audit".
- Fixes (render side only, `git diff src/sim` identical): `anim.blend_pose` / `Blender` (2 to 4 frame ease at state changes, gait phase from measured travel, attack ease ends before the first live frame, impact and knockdown states excluded); backdash / back-turn feet not planted; attack slide-step planted flag only where the body stands; crouch pelvis 0.33 (head top 0.11 m over the hurt cylinder, was 0.18); jump tuck and apex arms eased; crouch punches (d+1, d/b+2 ducked, d/f+1, d/f+2 half) keep a low posture and strike in the lower Mid band.
- Tests: +16 `test_move_*` (anim 30 -> 46, total 584); one assertion relaxed (`test_anim_strike_tip_matches_sim_hit_volume` home threshold 0.3 -> 0.2). Sim tests and goldens untouched.
- Open: the sim keeps the standing hurt cylinder during Attack (a ducking d+1 is still hit high), wall slide still slides sideways 0.019 m per tick. NOT seen on screen (no window): watch list in render.md.

## 2026-12-23 (roadmap Phase 1: hand moves, buttons 1 and 2; ADR 0019)

- `ATTACKS` is now the command table: `Move_Def` gained `button`, `dir` (`Cmd_Dir`), `link_to`, `cancel_until_frame`, `source` (`Move_Source`), flags `Launches_On_CH` and `String_Link`. 19 rows: 1..4 neutral per button, 5..8 wake attacks, 9..15 directional hand moves, 16..19 string links. `Fighter.atk` is still one i32 (no layout change). Direction is read from the canonical pad on the press-edge frame; buttons 3 and 4 ignore it.
- Moves: `1`, `2`, `d/f+1`, `d/f+2`, `f+2`, `b+2`, `b+1`, `d+1`, `d/b+2`; strings `1,2`, `2,1`, `d/b+2,2`, `b+2,1` (link windows in the data, buffered follow-up fires once). WS+1 / WS+2 deferred to Phase 6, `d/f+2` CH launch to Phase 10 (flag only).
- Golden proof (per-frame dump of both fighters, old vs new vs ablated): `GOLDEN_HASH_900` 0x770c841c5b4b4397 -> 0x1c9172deca0e0060 (the script presses `{Right,B1}`, first diff at step 182 when the jab lands: stun 24 -> 26); `GOLDEN_COMBAT_HASH` 0x170b284d4673cebe -> 0x9ae02a599996d9b2 (first diff at step 315: P2 `d/f+1`, atk 1 -> 9); `GOLDEN_KBD_HASH` unchanged. Ablated tree is identical to the old tree for every frame.
- Existing tests edited (old graybox Mid id 2 became `d/f+1`, id 9): block, kd, wake, bt, common (`is_move_row`), p0 (two renamed pins, matrix loops), smoke and sim_test (golden comments), anim (IK and strike tip loop all rows). Full list in ADR 0019.
- Anim: Mid-level hand punches get lunge and drop so the fist reaches the volume.
- Tests: +34 `test_p1_*` (category `p1`), 517 sim + 3 + 30 + 18 = 568. `make framedata`: 0 unverified rows; `make transitions`: no flags. Reference JSON: 10 rows `implemented` / `tested` with `ours` notes.
- Next: Phase 2 (kicks). NOT seen on screen (no window); play-test list in combat.md 8c.

## 2026-12-23 (Decision 7: opposite cardinals are neutral; ADR 0018)

- `sim.canonical_input` (junk dropped, L+R and U+D cleared, buttons untouched) now runs once in `step`, before the ring, `prev_input`, edges and taps. Recordings store the canonical pad; text format `kkk-rec 2`, v1 files rejected (`Old_Version`).
- Golden proof (per-frame dump of both fighters, old vs new tree): `GOLDEN_HASH_900` and `GOLDEN_KBD_HASH` unchanged; `GOLDEN_COMBAT_HASH` 0xa35a5d944d497e4f -> 0x170b284d4673cebe, first diff at step 124 (P2 U+D), identical to the old tree for all 900 frames with the pairs stripped. Random differential 2000 x 400 frames: no difference in games without opposite cardinals, none before the first opposite tick in the others.
- Existing tests reviewed and edited (listed in the ADR): integ ring shadow, sad socd never dashes, socd phantom edge (moved), crouch near misses, Run + back (renamed). New category `socd` (14 tests). 483 sim + 3 + 30 + 18 = 534.
- Next: Phase 1 (hands). NOT seen on screen (no window).

## 2026-12-23 (Phase 0 finished: stun exit through recover_free)

- User decision "finish phase 0": `STUN_RECOVER_FREE` removed, Hit_Stun / Block_Stun end through `recover_free` (held `b` = Guard, not Walk_B). ADR 0017 amended with the golden proof.
- `GOLDEN_HASH_900` 0x2fc70488ac676a43 -> 0x770c841c5b4b4397 (per-frame dump: identical for frames 0..204, first diff at step 205 where P2 leaves Hit_Stun with `b` held). `GOLDEN_COMBAT_HASH` / `GOLDEN_KBD_HASH` identical per frame, unchanged.
- Tests: `test_block_stun_frames_and_no_chip` edited (Guard after blockstun with `b`), +5 `test_p0_*`; 469 sim + 3 + 30 + 17 = 519. `make transitions`: no flags.
- Next: Phase 1 (hands) when the user says go. NOT seen on screen (no window).

## 2026-12-23 (roadmap Phase 0: Move_Def, frame advantage, counter-hit; ADR 0017)

- `Attack_Row` became `Move_Def` (alias kept): added `id`, `damage` / `chip_on_block` / `hitstop` (data only, health-free game), `ch_hitstun`, `cancel_from_frame`, `flags`; same numbers. `frame_advantage` (pure, from the data) is checked against the real sim and printed in `make framedata` section 10.6. Counter-hit (hit during the defender's attack startup, not a trade) is stored in `block_stance` of the Hit_Stun (2): no layout change. `hit_stun_length` picks `ch_hitstun` when set (all 0 today).
- Stun exit through `recover_free` was first built as the off switch `STUN_RECOVER_FREE`; enabled and the switch removed in the entry above.
- Tests: +30 sim (category `p0`) and the notation-script helper `tests/sim/script_helper.odin` (`game:replay`). 464 sim + 3 + 30 + 17 = 514. Goldens unchanged. One existing helper edited: `check_invariants` allows `block_stance` 2 in Hit_Stun.
- Buffers stay 4 / 6 / 16 (user decision; roadmap asks 8 f). Next: Phase 1 (hands) when the user says go. NOT seen on screen (no window).

## 2026-12-23 (roadmap saved)

- Saved the user's master checklist (Phases 0-13) as [roadmap.md](roadmap.md) with a built / not built table and six decisions to settle before Phase 2 (health returns or not, hit levels `sl` / `throw`, buffers 8 / 6 vs ours 4 / 6, sidestep 42 f, per-fighter numbers, just-frame matcher). Plan only, no code.

## 2026-12-23 (markdown lint, knowledge sync)

- Added `.markdownlint-cli2.jsonc`, `make lint` / `make lint-fix` (markdownlint-cli2 via npx): 238 auto-fixes in 35 files plus 8 by hand; the transitions generator now emits valid headings and one trailing newline. Rules turned off on purpose: MD013 line length, MD060 table style, MD033, MD041; hard tabs allowed in code blocks.
- Synced CLAUDE.md, README, setup.md with `src/replay`, `tests/replay` and the lint targets. Commits: `ce64ab9` (replay, ADR 0016), `7624d92` (lint).
- Next: user plays F6 / F7 and the new movement; Phase 2 (attacks, move matcher on the replay notation) when the user says go.

## 2026-12-23 (command pattern)

- User asked for state + command pattern to record movesets. State pattern already existed (ADR 0007). Added `src/replay` (ADR 0016): `Command`/`Recording`/`Player`, Tekken notation parser/formatter, `.kkkrec` text file, F6 record / F7 replay in the game, REC/PLAY HUD line, 17 tests in `tests/replay`. Sim untouched (434 sim tests, golden hashes unchanged).
- Tried canonicalizing L+R/U+D in `sim.step`: it changed the golden hash and broke 6 tests, reverted; recordings keep the raw pad and write opposing directions as `0xNN`.
- Next: on-screen check of F6/F7 by the user; add a sim-version field before sharing replays; Phase 2 reuses the notation for move data.

## 2026-12-23 (smooth, fast, compatible transitions; ADR 0015; the non-attack movement set is complete)

- Audit tool `tools/transitions` (`make transitions`, `scripts/transitions.py`) drives the real sim: every one of the 47 states x 22 input classes x P1 / P2, target, kind, latency, flags. Output: [transitions.md](../docs/systems/transitions.md) (generated) and a marker block in movement.md section 21.6. First run found ONE flag (DEAD FRAME `Run > Neutral > Attack`), no STUCK / FLICKER / ASYMMETRY, plus matrix gaps (Landing, Guard, Backdash, Dash_F, Rising dropped taps; held Up cost a 33 f hop cycle).
- Fixes: one `recover_free` helper (`recover_held` removed), 18 buffered `(buf)` rows, Guard cancellable from frame 4 (`GUARD_CANCEL_FRAME`), held Up cancels Landing from frame 1 (hop cycle 30 f), Run release runs the Neutral rules the same step. Kept as lockouts with reasons: knockdown / wake chain (ADR 0010), Bt_Turn, attacks and stuns, Pre_Jump / Jump.
- Golden hashes: GOLDEN_HASH_900 0xa63d89b1e7e53c36 -> 0x2fc70488ac676a43, GOLDEN_COMBAT_HASH 0xad52c211375a9899 -> 0xa35a5d944d497e4f, KBD unchanged. Proof: per-frame dump of the pre-trans tree vs the new tree; all four `SMOOTH_*` switches off = identical on every frame; ROWS alone diverges at frame 340 (g900) / 25 (gatk), REJUMP alone at 454 / 399, RUN and RECOVER alone identical (proven by the trans tests, which fail with the switch off).
- Tests: +21 sim (category `trans`), 434 sim + 3 pace + 30 anim = 467. `tools/framedata` now verifies the `Back_Hold` rows (0 FAIL). movement-next.md folded into movement.md (sections 21 and 23) and deleted.
- Decisions to confirm: movement.md 21.4. NOT seen on screen (no window): the feel of the 30 f hop, Guard cancel timing.

## 2026-12-23 (back-turned stance, landing, full crouch + rise window, wall slide, sidewalk ease-out, crouch-dash chain; ADR 0014)

- Built items 1-6 of the former movement-next spec (now movement.md section 23) plus the user's sidewalk ease-out: 5 new states (`Bt_Neutral`, `Bt_Walk_Away`, `Bt_Turn`, `Bt_Crouch`, `Landing`, 47 total), `bt_gate` with a cos 122 / cos 118 hysteresis, no guard while back-turned (reverses the ADR 0011 decision), Landing 4 f after every jump (hop cycle 29 -> 33 f), crouch-posture counter in `hold_age` (no layout change), Rising only after an 11 f full crouch (7 f window, 3 new cancel rows), `wall_slide`, 6 new `CD>` cancel rows from frame 6, Sidewalk ease-out over 6 f.
- Tests: +60 sim (bt 16, land 8, rise 10, wall 7, cdchain 9, ease 10), 413 sim total; `check_invariants` gained timed-state and posture-counter checks. 3 goldens changed, proven per frame (ADR 0014).
- Decisions for the user to confirm: movement.md 22.7.
- NOT seen on screen (no window): back-turned poses, landing dip, ease-out feel, wall slide, crouch-dash chain feel.
- Next (done below): item 7, smooth transitions.

## 2026-12-23 (tests moved to /tests, movement docs re-synced, ADR 0013; no gameplay change)

- All tests moved from `src/{sim,anim,pace}` to `tests/{sim,anim,pace}` (packages `sim_tests`, `anim_tests`, `pace_tests`); code imports via the new `game` collection. Private internals the tests need are exposed by `src/sim/testing.odin` and `src/anim/testing.odin` (thin `test_*` wrappers and read-only views); `tests/sim/prelude.odin` and `tests/anim/prelude.odin` alias the public API so the test bodies stayed unchanged. Edited: the source-scan and `#load` paths, the private-table uses in the state / wake tests (`state_table()`, `ground_rules()` ...), `scripts/test_cat.py`, `Makefile` (`check` covers the test packages, `test` runs `tests/*`), `scripts/common.py`. Nothing stayed beside the code.
- Proof: sorted `@(test)` names identical before and after (385), per-category counts identical (happy 28, sad 16, poison 7, chaos 9, integ 9, smoke 8, sync 8, zero 8, ladder 2, upwin 10, block 19, atk 42, state 19, kd 35, wake 54, face 9, roll 35, crouch 26), totals sim 353 / pace 3 / anim 29, `make fuzz` (2M, 353 passed), 3 game runs without leak lines, `make smoke`; golden hashes unchanged (`0xe44850d696a04c1d` / `0xbc59aded461c65df` / `0xf4c310e980b95c36`).
- Docs re-synced with the code: movement.md is the single source for non-attack movement and the ground game (42 states, constants table regenerated with verified file:line, full getting-up input table in section 20.1, test counts, decision log 22-25); duplicated tables removed from sim.md (movement rules, tuning) and grounded.md (input table, roll rules); stale text fixed in facing.md, combat.md, render.md, architecture.md, INDEX, README (controls, structure, roadmap), ADRs 0005-0011 (status / supersede notes), movement-next.md (quickstand built, review chatter removed); new `docs/systems/tests.md` and ADR 0013; link / path / line-citation checker run clean.
- Added the user's last queued item: "smooth, fast, compatible transitions" (the former movement-next.md section 7, now movement.md section 21, pointers in movement.md section 21, INDEX, README roadmap). Spec only, not built.
- Next: play-test, then the queued movement passes in order (back-turned, landing, crouch-rise buffer + wall slide, crouch-dash chaining, then the transition audit).

## 2026-12-23 (crouch movement, roll chaining, rolls start by double tap, quickstand; ADR 0012)

- New states `Crouch_Walk` (`d/f`, instant, 0.030 m/f) and `Crouch_Dash` (`f,n,d,d/f` read from the ring, 14 f, 0.090 m/f), appended to `Fighter_State`; ground rules `crouch_dash` and `crouch_walk`; plain Crouch for blocking; facing realigns; rig poses + F5 labels. `d/b` never moves.
- Rolls (final rule after three user changes during the pass; hold-to-keep-rolling and f,f / b,b starts were built, tested and then removed): while lying, ONE tap (or a key already held) of f / b / u / d rolls once at once; a 2nd tap of the same direction within 10 f while it runs queues exactly one more roll (`ROLL_CHAIN_MAX` 2, `kd_stay` ordinal + `hold_age` marker, no new field, room check against pushbox / arena); holding never chains (one roll, then the held key acts); plain u = Wake_Stand / d = Wake_Crouch and the 8 f pending on the ground are gone, `d/b` still crouches at once; `b` tap + `b` held 7 f cancels Roll_B into Wake_Backdash; kicks beat the direction (1 f `kick_maturing` grace). `ROLL_HOLD_FRAMES` removed.
- Last user change of the day: plain `d` / `d/b` while lying = `Wake_Crouch` (low shield, no roll); foreground side roll only on `d+1`; new forward diagonal rolls `Roll_FL` (u/f) / `Roll_FR` (d/f), two keys within 1 f form the chord, a plain direction starts 1 f after its press. Goldens unchanged (the scripts never lie down).
- Quickstand: `u` in the Kd_Bounce tech window = `Quick_Stand` (12 f), see ADR 0012.
- Goldens changed (d/f now crouch-walks at once instead of walking standing for 8 f): `GOLDEN_HASH_900` `0xf38263daccc7c433` -> `0xe44850d696a04c1d`; the atk golden script seed moved 424242 -> 424245 (d/f moved the old one out of combat) `0xfb19d89ac78af639` -> `0xf4c310e980b95c36`; KBD golden unchanged. Proof in ADR 0012.
- NOT seen on screen (no window).

## 2026-12-23 (wakeup / rolls / tech rolls / wake attacks, ADR 0010; facing fix, ADR 0011)

- grounded.md steps 2-5 built: 13 new states, `WAKE_RULES` (`states_wake.odin`), pending buffer reuse, end-of-recovery helper, tech rolls in the 7 f bounce window (`Attack_Row.can_tech`), wake attacks (rows 5..8, built ahead of schedule), geometry invulnerability + 8 f tech flag, debug keys 4 / 5, rig poses (`src/anim/states_wake.odin`, `Spec.roll`), on-screen state label (F5), F1 "last wake input". No new hashed field.
- Facing fix (user): `face` no longer re-aims every step; snap only on Walk_F / Dash_F / Run / Sidestep / Sidewalk and at attack start; `toward` passed to every motion hook; camera follows the P1-P2 line. Goldens changed: `GOLDEN_HASH_900` `0xf38263daccc7c433`, `GOLDEN_COMBAT_HASH` `0xfb19d89ac78af639` (KBD unchanged). Differential proof in ADR 0011.
- Existing tests edited (forced): `check_invariants` (wake attack ids), `test_state_*` sets + bad-enum probe 24 -> 40, `test_kd_happy_crouching_defender`, `test_kd_happy_no_input_changes_anything_while_down` (only Air_Hit and Wake_Stand), `test_kd_sad_button_spam_while_grounded_does_nothing` (rewritten: the grounded states now read input), `test_air_facing_lock`, `test_block_facing_locked_during_attack`, 2 golden constants, anim `ALL_STATES`.
- Tests: 288 sim (229 + 50 wake + 9 face), 26 anim, 3 pace.
- NOT verified visually (no window): movement.md 12.K.

## 2026-12-22 (knockdown loop, grounded build step 1, ADR 0009)

- Built grounded.md step 1 + debug harness: Absolute knocks down (`knockdown` + `orient` columns in `ATTACKS`), 7 new states (`Air_Hit`, `Kd_Bounce`, `FUFA/FDFT/FUFT/FDFA`, `Wake_Stand`) as lockouts through `STATE_TABLE`, 0.3 m grounded hurt volume (geometry decides High/Mid whiff, Low/Absolute hit), `force_knockdown` / `reset_match` (debug, not an input), keys 1/2/3 (target P1 by default per user correction, Shift = P2; debug stay-down 600 f via hashed `kd_stay`, real hit 60 f), rig poses (`Spec.tilt`, lying / bounce / air / rise), F1 overlay + README.
- Layout: `Fighter` 156 -> 164 B (`kd_orient`, `kd_stay`), `Game_State` 336 B. Goldens: `GOLDEN_HASH_900` `0x632e158e47c2f3da` -> `0x3e623f790af7bada`, `GOLDEN_KBD_HASH` `0xa918e557069d6d7f` -> `0xbc59aded461c65df`, `GOLDEN_COMBAT_HASH` `0xd4fcf391b2e8b9cc` -> `0xa05c0f29626e73ec`. Cause: layout only. Proof: the previous tree vs the new tree, field-by-field hash of every old field per frame (kbd 71 f, combat 900 f) + final state of script 900: all 980 output lines identical (also with the knockdown row disabled); the old combat fuzz never lands an Absolute.
- Existing tests edited (forced): size asserts 320 -> 336 / 156 -> 164 (poison, state), enum-count / table-set tests (`state`: update set + motion set gain the new states, bad-enum list 17 -> 24), `every_state_reachable` skips the knockdown states (covered by kd tests), `check_invariants` extended (airborne = Jump or Air_Hit, kd fields, timers), the three golden constants, and five block tests that used the Absolute as a plain hit: `hitstun_frames_on_hit`, `pushback_exact_and_radial`, `simultaneous_trade_is_symmetric` (knockdown row expects `Air_Hit` / skips the pushback check), `one_hit_per_move` (air part now uses the Mid).
- Tests: 229 sim (194 + 35 kd), 20 anim (14 + 6), 3 pace; all green incl. `make fuzz` (2M).
- NOT verified visually (no window): see movement.md 12.J and combat.md 8b.
- Next: wakeup movement (stand with inputs, crouch, rolls), tech rolls in `Kd_Bounce`, wakeup attacks.

## 2026-12-22 (procedural humanoid rig: hands and feet, render-only)

- User decision: human-like fighters so the feet and hands are visible; stick-figure rig, buttons 1 = left hand, 2 = right hand, 3 = left foot, 4 = right foot (levels / numbers in `combat.odin` unchanged). ADR 0008.
- New package `src/anim`: `pose_for(Fighter, who) -> Pose`, a pure function of sim state (gait phase = sim speed x `state_frame` / stride; attack extension from startup / active / recovery), fixed bone lengths, two-bone IK, planted-foot and striking-limb flags. Every `Fighter_State` has a pose (exhaustive switch, no default). Striking tip lands on the sim hit-volume centre (reach, band middle).
- Render: rig drawn with prisms and spheres (left limbs darker, hands / feet bright, striking limb yellow); `F3` = old capsules, `F4` = foot trail (render-side ring of 60 ticks), F1 overlay gains `feet`, `stride phase`, `striking` lines. Sim untouched (`git diff src/sim` empty, goldens equal, 194 sim + 3 pace tests unedited and green).
- 14 anim tests (`make test`): bone lengths over all states and 5000 random states, poisoned fields never NaN, P1/P2 mirror, feet alternate with the expected stride, no planted-foot slide (walk, backpedal, dash, run, sidewalk), IK reach, strike tip vs `sim.attack_volume` for all 4 attacks, crouch / jump / guard, purity, state coverage.
- NOT verified visually (no window / screenshot in the agent shell). Play-test: movement.md section 18.
- Next: play-test the rig, tune `ATK_LOOKS` / gaits, blend between states, later glTF skeleton behind `Pose`.

## 2026-12-22 (state pattern + file split, zero behaviour change)

- User: "clean the code so we have state pattern on our movements and we dont override things". ADR 0007: `STATE_TABLE` handler table (`enter / exit / update / control / motion`) outside `Game_State`, ONE transition function `enter_state` (only place that assigns `Fighter.state`), rule priority as ordered tables (`CANCEL_TABLE`, new `INTERRUPT_TABLE`, new `GROUND_RULES` with 14 named rows).
- `sim.odin` (1039 lines) split into `fighter`, `input`, `state`, `cancel`, `states_ground/dash/side/air/combat`, `push`, `combat`, `sim`. Exit hooks now do the cleanup callers used to repeat (Jump lands, Attack drops the move, stun clears its fields); `separate` / `separate_push` share `overlap_axis`; `enter_stun` replaced the duplicated hit / block reaction code.
- Proof of no behaviour change: all 175 existing tests unedited and green, golden hashes identical (`0x632e158e47c2f3da`, `0xa918e557069d6d7f`, `0xd4fcf391b2e8b9cc`), a differential run of the old and new sim (4000 random 400-frame games, random byte poisoning, hash compared every frame) with 0 divergences, `make fuzz` (2M) green, `make run -frames=120` x3 no leaks, `make smoke` ok.
- 19 new tests (`make test-cat CAT=state`, 194 total): handler rows, hook order / exactly-once (spy table), source scan for `.state =`, POD walk, step / rule / cancel order vs docs, priority behaviour.
- Docs: ADR 0007, sim.md (architecture, step order, priority tables, file map, how to add a state / attack), movement.md sections 16 (blocking and hit levels) and 17 (architecture), re-pointed constants to `fighter.odin:N`, combat.md refs, `make framedata` regenerated, architecture.md, INDEX.md. No commit made.
- Next: play-test blocking (movement.md 12.I, combat.md section 8), tune the attack table, then per-character moves.

## 2026-12-22 (blocking only: health, damage and KO removed)

- User decision: "we just do blocking and not health". Removed `Fighter.health` and `out_dmg`, `START_HEALTH`, the `dmg` column of `ATTACKS`, the `KO` state (+ absorbing logic, `knock_out`), HP bars, damage text and the K.O. banner. Kept: hit levels, defence matrix, geometry evasion, Hit_Stun/Block_Stun + pushback, trades, wireframes, HIT/BLOCKED/WHIFF flash. `Fighter` 164 -> 156 B, `Game_State` 336 -> 320 B.
- Tests: 3 KO tests deleted, damage/hp asserts replaced by hit/block/whiff-kind asserts (175 total, 42 combat). Goldens recomputed (layout shrink only); a field-by-field hash of the old tree vs the new one is identical for the 900 f movement script, the KBD script and the combat script, so no behaviour changed.
- Docs: ADR 0006 amendment, combat.md, sim.md, render.md, movement.md, README, INDEX. No commit made.
- Next: play-test blocking; the state-pattern / file-split cleanup the user asked for comes as a separate pass.

## 2026-12-22 (combat first pass: Tekken-style blocking)

- Built four hit levels (High/Mid/Low/Absolute), stance-based blocking, hit/hurt volumes, damage, blockstun/hitstun, pushback, KO (ADR 0006, docs/systems/combat.md). Graybox attacks on buttons 1..4 (Absolute = unblockable but evadable).
- New states Attack/Hit_Stun/Block_Stun/KO, 9 new Fighter fields (Fighter 164 B, Game_State 336 B), facing locked during Attack so sidestep/sidewalk/backdash evade; simultaneous symmetric resolution (trades, mirror-tested).
- Render: HP bars, hit/block/whiff flash, KO banner, F1 wireframes of hurt and hit volumes. 45 new tests (178 total, `make test-cat CAT=block|atk`), `make fuzz` green. Goldens changed on purpose (layout + the script's B1 now attacks); movement proven byte-identical with B1 stripped.
- NOT verified visually (no window screenshots). Needs the user to confirm the decisions marked "confirm" in combat.md section 9 and to play-test section 8.
- Next: play-test blocking, tune the attack table, then per-character moves (JSON), counter-hit/launchers, round logic.

## 2026-12-22 (movement perfection pass)

- Run + single Up/Down starts a Sidestep; Back in Run goes to Guard; wall overlap converges to <= 1/1024 m.
- Up,Up decoupled from jump latency: takeoff 8 f, u,u window 12 f, late cancel snaps a hop back to a sidestep.
- Crouch release no longer arms a d,d tap (not Tekken-like); u,u / d,d need a quick first tap (<= 6 f).
- LOW LATENCY (default) / SMOOTH render toggle on F2, F1 pacing readout (src/pace), F1 key was never wired: fixed.
- All movement docs merged into docs/systems/movement.md (frame data generated by `make framedata`); 133 sim + 3 pace tests.
- Golden hashes changed on purpose (takeoff 12 -> 8 f, down_dirty removed).
- Next: play-test checklist on the Mac (movement.md section 12), tune SLOW? knobs, then blocking / hit-hurt boxes.

## 2026-12-22 (movement v2 + phase 2 + test suite)

- Movement Rules v2 (timings, tap/hold, run distance rules, rising, crouch_block, air facing lock), vertical pending buffers (up 12f / down 8f, d,d window 12f), diagonal jump bypass, sideways chain grace (12f), held-Up auto-hop, body push 85/15 by role.
- Phase 2: 16-frame input ring buffer, data-driven cancel table (22 rows incl. KBD), cancel input buffering (6f), Guard state, F1 debug overlay.
- Fixed: double-tap must have no other direction press in between (all four taps + cancel rows).
- Test suite: 107 tests in 9 categories (happy/sad/poison/chaos/integ/smoke/sync/zero/ladder), `make test-cat`, `make fuzz`; found+fixed state corruption (sanitize at top of step). Golden hash 0xfeab5a072f3a91f2.
- Ladder finding: skill raises cancels/evasion, not retreat distance (KBD retreats less than raw backdashes; its value is guard coverage once blocking exists).
- Open: play-test feel (pre-jump 12f, crouch delay 8f, grace 12f), merge movement.md tables, blocking/hitboxes next, micro-step/wavedash/sway backlog.

## 2026-12-22 (graybox)

- Built the graybox: `src/sim` (fixed-point movement: walk, crouch, jump w/ 6f pre-jump, double-tap sidestep, hold sidewalk, dash/backdash/run, pushbox, arena), `src/render` (sokol_gl capsules, grid, midpoint camera, debugtext HUD), `src/main.odin` (60 Hz accumulator, WASD/arrows, `-frames=N`). 21 sim tests; golden hash `0xd8aaadd338e18a2a`.
- Reviewed by code-reviewer; fixed SOCD phantom edges, sidewalk pickup, input masking, state_frame cap, leak reporting, version check. Added Makefile + `.odin-version` pin.
- Specs saved: README, `systems/moveset.md`, `systems/movement.md` (cancel chains = Phase 2).
- NOT yet verified visually (agents cannot screenshot): camera feel, pre-jump window (6f tight; consider 8-10), shadow blend, HUD size on retina.
- Next: user play-test (`make run`), tune; then input ring buffer + cancel table, hit/hurt boxes.

## 2026-12-22 (design)

- Saved README.md (concept, roster, controls) and `docs/systems/moveset.md` (universal moveset, combat rules, archetypes) from user specs. 8 open spec questions listed in moveset.md.

## 2026-12-22 (decision)

- User: get everything working on macOS first; Linux/Windows later.

## 2026-12-22 (session 3b)

- Made setup cross-platform: Python `scripts/{common,setup_deps,build,shaders}.py` (mac Metal / Linux GL / Windows D3D11), `tools/smoke` stack test, CI matrix. Mac verified; Linux/Windows unverified until CI/real run.

## 2026-12-22 (session 3)

- Adopted user's 3D Tekken-style sokol stack (ADR 0004; supersedes raylib). ADR 0005 accepted: fixed-point sim (cross-platform online).
- Installed deps in `third_party/` (sokol-odin, sokol-shdc, dcimgui, enet); scripts/setup_deps.sh pins them; smoke test passed. ggpo vendor is Windows-only.
- Next: build graybox (step 1) — `src/sim` fixed-point vec3 + capsules, sokol window, midpoint camera.

## 2026-12-22 (session 2, later)

- Removed all Odin code (`src/sim`, `src/game`) on request — not wanted yet. Docs/ADRs kept; `docs/systems/sim.md` is now design-only. `src/` is empty.

## 2026-12-22 (session 2)

- Installed Odin (dev-2026-12, Homebrew). Filled GDD (fighting game, assumptions flagged). ADRs 0001 raylib, 0002 deterministic POD sim, 0003 memory.
- Built `src/sim` via odin-engineer: fixed-point, input, fighter movement, RNG, state_hash, 8 tests incl. golden hash. Reviewed by code-reviewer; fixed rounding/saturation, layout asserts, state_frame convention.
- Setup fixes: `-no-entry-point` for library pkgs, contextless/no-padding rules in odin-conventions.
- Next: pushbox + attack state/frame data; `src/render` with raylib and 60 Hz accumulator loop (apply ADR 0003 arenas/tracking allocator); input mapping.

## 2026-12-22

- Project scaffolded: CLAUDE.md, agents, skills, docs/ knowledge base.
- Next: pick rendering lib, write first ADR, create `src/game` entry.

## 2026-12-23 (control feel, ADR 0031)

- Sim: buffered movement (8 f) out of attack recovery, stuns and wake moves; held-crouch hurt cylinder (`Fighter.resume`, 5 f); clean cancel of a single when a reserved chord partner arrives. Fighter 192 B, Game_State 392 B; goldens moved, proofs in ADR 0031. New category ctrl (23 tests), recording control_feel.
- Next: play-test the buffer feel (window 8, crouch dash stays unbufferable); Phase 6 extends `resume` for FC / WS.
