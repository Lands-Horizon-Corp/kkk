# Setup (macOS, Linux, Windows)

```
python3 scripts/setup_deps.py          # once per machine; idempotent, pinned versions
python3 scripts/build.py run tools/smoke   # expect: smoke ok
```
`third_party/` is gitignored. Python 3.8+ and git are required everywhere.

## Per-platform prerequisites

| OS | Backend | Install first |
| --- | --- | --- |
| macOS (arm64/x64) | Metal | Xcode CLT (`xcode-select --install`), Odin; script runs `brew install enet` |
| Linux (x64) | OpenGL 4.1 core | `sudo apt install build-essential libx11-dev libxi-dev libxcursor-dev libgl1-mesa-dev libasound2-dev libpulse-dev libenet-dev` + Odin |
| Windows (x64) | D3D11 | Visual Studio Build Tools (MSVC), run from *x64 Native Tools Command Prompt*; Odin. ENet ships with Odin |

## Pinned deps

| Dep | Pin |
| --- | --- |
| sokol-odin | floooh/sokol-odin `f9b96f4` |
| sokol-shdc | floooh/sokol-tools-bin `4f5b279` (binaries for all 5 platforms) |
| Dear ImGui (C API) | floooh/dcimgui `ebdf876` |
| Odin | `dev-2026-12` (Homebrew on mac; others: odin-lang.org or the CI action) |
Ships with Odin: cgltf, miniaudio, stb, ENet (bindings), fontstash.

Imports: `import sg "sokol:gfx"` (`app`, `time`, `gl`, `imgui`, `audio`, ...).

## Scripts

`scripts/common.py` (platform logic) · `setup_deps.py` · `build.py` · `shaders.py` · CI: `.github/workflows/ci.yml` runs setup + smoke on macOS, Ubuntu and Windows.

## Verification status

- **macOS arm64: verified** locally (2026-12-22): fresh `setup_deps.py` + smoke test passed.
- **Linux x64 and Windows x64: written but NOT yet run.** First real check is the CI workflow (needs the repo pushed to GitHub) or running the two commands above on those machines. Expect small fixes on first run (package names, MSVC paths). Treat this table as the source of truth and update it.
- Not covered: Linux arm64 (sokol script is x64-only), Intel mac untested, web/wasm.

## Known limits

- `vendor:ggpo` is Windows-only; rollback netcode = ENet + our own layer over the deterministic fixed-point sim (ADR 0002/0005).
- Sokol imgui uses non-docking Dear ImGui (swap `src` -> `src-docking` in `setup_deps.py` for docking).
- sokol-odin is community-maintained; bump pins deliberately and re-run the smoke test on all 3 OS.
