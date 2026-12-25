# Dev shortcuts. Everything goes through scripts/*.py so flags stay in one place.
# Usage: make help
PY   ?= python3
ARGS ?=

.DEFAULT_GOAL := help
FUZZ_ITERS ?= 2000000
CAT ?= happy
.PHONY: help setup version check test fuzz test-cat build run smoke shaders framedata latency gate transitions shots realloop smooth lint lint-fix

help: ## show this help
	@grep -E '^[a-z-]+:.*##' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  make %-9s %s\n", $$1, $$2}'

setup: ## install/build pinned third-party deps (once per machine)
	$(PY) scripts/setup_deps.py

version: ## show pinned vs installed Odin
	@echo "pinned:    $$(cat .odin-version)"; echo "installed: $$(odin version)"

check: ## type-check + vet src/sim, src/pace, src/anim, src/replay, src/shots, tests/* (incl. tests/combo), tools/framedata, tools/transitions, tools/shots, tools/replayhash and src
	$(PY) scripts/build.py check src/sim -no-entry-point
	$(PY) scripts/build.py check src/pace -no-entry-point
	$(PY) scripts/build.py check src/anim -no-entry-point
	$(PY) scripts/build.py check src/replay -no-entry-point
	$(PY) scripts/build.py check src/shots -no-entry-point
	$(PY) scripts/build.py check src/smooth -no-entry-point
	$(PY) scripts/build.py check tests/sim -no-entry-point
	$(PY) scripts/build.py check tests/pace -no-entry-point
	$(PY) scripts/build.py check tests/anim -no-entry-point
	$(PY) scripts/build.py check tests/replay -no-entry-point
	$(PY) scripts/build.py check tests/shots -no-entry-point
	$(PY) scripts/build.py check tests/combo -no-entry-point
	$(PY) scripts/build.py check tools/framedata
	$(PY) scripts/build.py check tools/transitions
	$(PY) scripts/build.py check tools/shots
	$(PY) scripts/build.py check tools/replayhash
	$(PY) scripts/build.py check tools/smooth
	@if ls src/*.odin >/dev/null 2>&1; then $(PY) scripts/build.py check src; fi

test: ## run the tests in tests/{sim,pace,anim,replay,shots}
	$(PY) scripts/build.py test tests/sim
	$(PY) scripts/build.py test tests/pace
	$(PY) scripts/build.py test tests/anim
	$(PY) scripts/build.py test tests/replay
	$(PY) scripts/build.py test tests/shots

fuzz: ## heavy sim fuzz (FUZZ_ITERS=2000000; categories chaos/poison/sync/integ scale with it)
	$(PY) scripts/build.py test tests/sim -define:FUZZ_ITERS=$(FUZZ_ITERS)

test-cat: ## one sim test category: CAT=happy|sad|poison|chaos|integ|smoke|sync|zero|ladder|upwin|block|atk|state|kd|wake|face|roll|crouch|bt|land|rise|wall|cdchain|ease|trans|p0|socd|p1|trans2|p2|p3|p4|p5|p6a|pb|xphase|ctrl
	$(PY) scripts/test_cat.py $(CAT)

build: ## build the game into bin/
	$(PY) scripts/build.py build src

run: ## build and run the game (ARGS="-frames=120" quits after N frames; -seconds=N watchdog; -play=<rec> replays and prints FINAL hash)
	$(PY) scripts/build.py run src $(if $(ARGS),-- $(ARGS),)

realloop: ## real game vs headless sim: play assets/recordings/*.kkkrec in the real loop (-play=), hashes must match (needs a visible window)
	$(PY) scripts/realloop_check.py $(ARGS)

smooth: ## frame by frame smoothness audit of assets/recordings/*.kkkrec (sim + anim, ADR 0030) -> build/smooth/REPORT.txt (ARGS="--dump" per tick TSVs, "--trace F0 F1 file" foot positions); exit 1 on a hard exceedance
	$(PY) scripts/build.py build tools/smooth
	./bin/smooth $(ARGS)

smoke: ## verify the whole third-party stack links and runs
	$(PY) scripts/build.py run tools/smoke

shaders: ## compile assets/shaders/*.glsl
	$(PY) scripts/shaders.py

framedata: ## regenerate movement.md section 10 and docs/systems/framedata.md (every attack row, Jin deviations vs assets/moves/reference/deviations.json, punish floor); exit 1 on an unexplained deviation
	$(PY) scripts/framedata.py
	$(PY) scripts/framedata_attacks.py

latency: ## regenerate docs/systems/input-latency.md (per state: attack / jump / dash E, buffer, lost press steps) from the real sim
	$(PY) scripts/input_latency.py

gate: ## ONE command: check, test, framedata, transitions, latency, smooth, realloop, lint, smoke -> one PASS / FAIL table, non-zero exit on any failure (FUZZ=1 adds make fuzz, 6+ min; needs a visible window for realloop)
	$(PY) scripts/gate.py $(if $(FUZZ),--fuzz,) $(ARGS)

shots: ## headless screenshots of the rig to build/shots/*.png (ARGS="--preset walk_f --every 4 --count 12 --view side"; shots --list)
	$(PY) scripts/build.py run tools/shots -- $(ARGS)

sequences: ## render every seq_* preset (real movement / attack sequences) to build/shots/ and write build/shots/SEQUENCES.txt
	$(PY) scripts/shots_sequences.py

lint: ## check all markdown with markdownlint (config: .markdownlint-cli2.jsonc; needs node)
	npx --yes markdownlint-cli2

lint-fix: ## auto-fix markdown lint problems (blank lines around lists, headings, fences ...), then report what is left
	npx --yes markdownlint-cli2 --fix

transitions: ## regenerate docs/systems/transitions.md + transitions-attacks.md (full matrices) and the transition summary in movement.md from the real sim
	$(PY) scripts/transitions.py
