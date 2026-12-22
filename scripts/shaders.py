#!/usr/bin/env python3
"""Compile assets/shaders/*.glsl -> .odin (Metal + HLSL5 + GLSL410, so one file runs on all OSes)."""
from common import *  # noqa

BIN = TP / "sokol-tools-bin" / "bin"
DIRS = {("Darwin", "arm64"): "osx_arm64", ("Darwin", "x64"): "osx",
        ("Linux", "arm64"): "linux_arm64", ("Linux", "x64"): "linux", ("Windows", "x64"): "win32"}

if __name__ == "__main__":
    exe = BIN / DIRS[(OS, ARCH)] / ("sokol-shdc.exe" if OS == "Windows" else "sokol-shdc")
    for f in sorted((ROOT / "assets" / "shaders").glob("*.glsl")):
        run([exe, "-i", f, "-o", f.with_suffix(".odin"), "-l", "metal_macos:hlsl5:glsl410", "-f", "sokol_odin"])
