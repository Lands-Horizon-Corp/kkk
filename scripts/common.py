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
    return [f"-collection:sokol={SOKOL}", f"-collection:game={ROOT / 'src'}", "-extra-linker-flags:" + " ".join(linker_flags())]


def need(tool, hint):
    if shutil.which(tool) is None:
        sys.exit(f"missing '{tool}': {hint}")


def check_odin_version():
    """Compare `odin version` with the pin in .odin-version. Set ODIN_SKIP_VERSION_CHECK=1 to bypass."""
    import os
    import re
    if os.environ.get("ODIN_SKIP_VERSION_CHECK"):
        return
    pin_file = ROOT / ".odin-version"
    if not pin_file.is_file():
        sys.exit(f"missing {pin_file} (pinned Odin version, e.g. 'dev-2026-12'); "
                 f"create it or set ODIN_SKIP_VERSION_CHECK=1.")
    pin = pin_file.read_text().strip()
    need("odin", "install Odin (see docs/setup.md)")
    r = subprocess.run(["odin", "version"], capture_output=True, text=True)
    out = r.stdout.strip()
    if r.returncode != 0:
        sys.exit(f"`odin version` failed (exit {r.returncode}): {(r.stderr or out).strip()}")
    # Output looks like "odin version dev-2026-12:709b1cf51": compare the version token only.
    m = re.search(r"\bversion\s+(\S+)", out)
    found = m.group(1) if m else out
    found = found.split(":", 1)[0]  # drop the commit hash
    if found != pin:
        sys.exit(f"Odin version mismatch: pinned '{pin}' (.odin-version), found '{found}' (raw: '{out}').\n"
                 f"Install the pinned release, or update .odin-version after re-running the smoke test "
                 f"(or set ODIN_SKIP_VERSION_CHECK=1).")
