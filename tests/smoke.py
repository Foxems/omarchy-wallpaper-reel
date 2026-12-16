import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import threading
import time

from art import landscapes


def usage(pid):
    proc = Path("/proc")/str(pid)
    ticks = sum(map(int, (proc/"stat").read_text().split()[13:15]))
    rss = int((proc/"statm").read_text().split()[1])*os.sysconf("SC_PAGE_SIZE")
    children = set()
    for thread in (proc/"task").iterdir():
        try:
            children.update((thread/"children").read_text().split())
        except FileNotFoundError:
            pass
    for child in children:
        cpu, memory = usage(child)
        ticks += cpu
        rss += memory
    return ticks, rss


def run(work, env, benchmark=False):
    with subprocess.Popen(["qs","--no-color","-p",work], env=env, stdout=subprocess.PIPE,
                          stderr=subprocess.STDOUT, text=True) as process:
        timeout = threading.Timer(45, process.kill)
        timeout.start()
        samples = 0
        try:
            for line in process.stdout:
                if "sample " in line and benchmark:
                    start = time.monotonic()
                    initial, _ = usage(process.pid)
                    if "playing" in line or "paused" in line:
                        def frame():
                            return subprocess.check_output(["grim","-t","ppm","-"],env=env)
                        first = frame()
                        time.sleep(.5)
                        assert (first != frame()) == ("playing" in line), "presentation mismatch"
                    time.sleep(max(0,5-(time.monotonic()-start)))
                    final, rss = usage(process.pid)
                    cpu = (final-initial)/os.sysconf("SC_CLK_TCK")/(time.monotonic()-start)
                    print(line.strip(), f"{cpu:.1%} CPU {rss/1024**2:.1f} MiB RSS")
                    samples += 1
                if "WARN scene" in line or "WARN qml" in line or "ERROR" in line:
                    if "Failed to load configuration" in line:
                        print(process.stdout.read())
                    raise AssertionError(line)
                if not benchmark:
                    print(line, end="")
            assert process.wait() == 0 and (not benchmark or samples == 5)
        finally:
            timeout.cancel()
            if process.poll() is None:
                process.terminate()


repo = Path(__file__).resolve().parents[1]
shell = Path(os.getenv("OMARCHY_PATH", "/usr/share/omarchy")) / "shell"
with tempfile.TemporaryDirectory() as d:
    work = Path(d)
    local = work / "Pictures/Wallpapers"
    local.mkdir(parents=True)
    preview = os.getenv("PREVIEW")
    if preview and preview != "fixtures":
        # Explicit test library, read-only media. Steam and personal config stay untouched.
        steam = work/".local/share/Steam/steamapps"
        steam.mkdir(parents=True)
        root = Path(preview).resolve()
        assert (root/"steamapps/workshop/content/431960").is_dir()
        (steam/"libraryfolders.vdf").write_text(f'"path" "{root}"\n')
        (work/"wallpaper-reel.json").write_text(json.dumps(dict(
            version=1, steam=True, saver=False, stars=[], styles={}, outputs={})))
    else:
        landscapes(local)
    theme = work / ".local/state/omarchy/current/theme"
    theme.mkdir(parents=True)
    source = Path(os.getenv("THEME", Path.home() / ".local/state/omarchy/current/theme"))
    for name in ("colors.toml", "shell.toml"):
        if (source/name).exists():
            shutil.copy(source/name, theme/name)
    for name in ("Commons", "Ui"):
        shutil.copytree(shell/name, work/name)
    shutil.copytree(repo/"i18n", work/"plugin/i18n")
    for pattern in ("*.js", "*.py", "*.qml"):
        for f in repo.glob(pattern):
            shutil.copy(f, work/"plugin")
    shutil.copy(repo/"tests"/("Preview.qml" if preview else "Smoke.qml"),work/"shell.qml")
    env = dict(os.environ, HOME=d, XDG_CONFIG_HOME=d, XDG_DATA_HOME=d, XDG_RUNTIME_DIR=d,
               XDG_CACHE_HOME=str(work/"cache"), QT_QPA_PLATFORM="wayland",
               WLR_BACKENDS="headless", WLR_HEADLESS_OUTPUTS="2", WLR_RENDERER=os.getenv("RENDERER","pixman"),
               CAPTURE=os.getenv("CAPTURE", d))
    if not preview:
        scene = work/".local/share/Steam/steamapps/workshop/content/431960/123"
        scene.mkdir(parents=True)
        (scene/"project.json").write_text('{"type":"scene","preview":"preview.png"}')
        (scene/"scene.pkg").write_bytes(b"fixture")
        shutil.copy(next(local.glob("*.png")),scene/"preview.png")
    for key in ("WAYLAND_DISPLAY","HYPRLAND_INSTANCE_SIGNATURE","SWAYSOCK","DISPLAY"):
        env.pop(key, None)
    # Exercise the opt-in QML fetch path without ever contacting a weather service.
    curl = work/"curl"
    curl.write_text("""#!/usr/bin/env python3
import json,time
print(json.dumps({"current":{"time":int(time.time()),"weather_code":61}}))
""")
    curl.chmod(0o700)
    env["PATH"] = d + ":" + env["PATH"]
    config = work/"sway.conf"
    config.write_text("swaybg_command -\noutput HEADLESS-1 mode 1600x900\noutput HEADLESS-2 mode 1920x1080 scale 1.25\n")
    with subprocess.Popen(["pipewire"], env=env, stderr=subprocess.DEVNULL) as pw, \
         subprocess.Popen(["sway","-c",config], env=env) as sway:
        try:
            for _ in range(100):
                if (work/"wayland-1").is_socket():
                    break
                time.sleep(.05)
            env["WAYLAND_DISPLAY"] = "wayland-1"
            assert (work/"wayland-1").is_socket()
            # Give the isolated headless seat a keyboard so QtTest has a focus window.
            with subprocess.Popen(["wtype","-k","Shift_L","-s","45000"],env=env) as keyboard:
                try:
                    run(work, env)
                finally:
                    keyboard.terminate()
            if preview:
                clips = list((work/"cache"/"wallpaper-reel").glob("*.mp4"))
                assert clips and all(p.name.endswith("-sample-24.mp4") for p in clips)
                raise SystemExit(0)
            state = work/"wallpaper-reel.json"
            data = json.loads(state.read_text())
            assert len(data["stars"]) == 2 and not any(o["current"] for o in data["outputs"].values())
            if os.getenv("BENCH"):
                display = next(iter(data["outputs"].values()))
                display["current"] = display["queue"][1]
                state.write_text(json.dumps(data))
                shutil.copy(repo/"tests/Benchmark.qml", work/"shell.qml")
                run(work, env, True)
        finally:
            sway.terminate()
            pw.terminate()
