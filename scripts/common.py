"""Shared platform logic for setup/build scripts (macOS, Linux, Windows)."""
import platform
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TP = ROOT / "third_party"
SOKOL = TP / "sokol-odin" / "sokol"
DCIMGUI = TP / "dcimgui"
OS = platform.system()  # Darwin | Linux | Windows
ARCH = "arm64" if platform.machine().lower() in ("arm64", "aarch64") else "x64"


def run(cmd, cwd=None, env=None):
    print("+", " ".join(str(c) for c in cmd), flush=True)
    subprocess.run([str(c) for c in cmd], cwd=cwd, env=env, check=True)


def imgui_lib() -> Path:
    return DCIMGUI / ("imgui.lib" if OS == "Windows" else "libimgui.a")


def linker_flags() -> list:
    lib = str(imgui_lib())
    if OS == "Darwin":
        brew = "/opt/homebrew/lib" if ARCH == "arm64" else "/usr/local/lib"
        return [lib, "-lc++", f"-L{brew}"]
    if OS == "Linux":
        return [lib, "-lstdc++"]
    return [lib]


def odin_flags() -> list:
    return [f"-collection:sokol={SOKOL}", "-extra-linker-flags:" + " ".join(linker_flags())]


def need(tool, hint):
    if shutil.which(tool) is None:
        sys.exit(f"missing '{tool}': {hint}")
