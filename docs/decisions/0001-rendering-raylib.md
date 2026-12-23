# 0001. Rendering: raylib (vendor:raylib)

- **Status:** superseded by 0004
- **Date:** 2026-12-22

## Context

Need window, input, audio, 2D drawing with minimal setup. Game is 2D; rendering must be fully separable from simulation (see 0002).

## Decision

Use `vendor:raylib` (ships with Odin, installed via Homebrew dependency). Rendering lives in its own package and only *reads* sim state; the sim package never imports raylib.

## Consequences

- Fast start, gamepad/audio included, cross-platform.
- If we outgrow it (shaders, effects), swap the render package only — sim is unaffected. Revisit with a new ADR then.
- Raylib global state is not thread safe; keep all raylib calls on the main thread.
