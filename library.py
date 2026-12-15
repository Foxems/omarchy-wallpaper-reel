"""Local catalogue and isolated media preparation. One JSON message per line."""
from concurrent.futures import ThreadPoolExecutor
import ctypes
import hashlib
import json
import os
from pathlib import Path
import re
import resource
import select
import stat
import subprocess
import sys
import tempfile
import threading
import time

HOME = Path.home()
LOCAL = HOME / "Pictures/Wallpapers"
THEME = HOME / ".local/state/omarchy/current/theme/backgrounds"
CACHE = Path(os.getenv("XDG_CACHE_HOME") or HOME / ".cache") / "wallpaper-reel"
FORMATS = {".jpg": "jpeg_pipe", ".jpeg": "jpeg_pipe", ".png": "png_pipe",
           ".webp": "webp_pipe", ".mp4": "mov", ".mov": "mov", ".m4v": "mov",
           ".webm": "matroska", ".mkv": "matroska", ".gif": "gif"}
LIMIT = 10000


def key(value):
    return hashlib.sha256(os.fsencode(value)).hexdigest()[:32]


def regular(path):
    try:
        info = path.lstat()
        if stat.S_ISREG(info.st_mode):
            return info
    except OSError:
        pass


def read(path, limit):
    info = regular(path)
    if not info or info.st_size > limit:
        return ""
    with os.fdopen(os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK), "rb") as f:
        return f.read(limit).decode("utf-8-sig", "replace")


def libraries(watch):
    roots = [HOME / part for part in (".local/share/Steam", ".steam/steam", ".steam/root",
             ".var/app/com.valvesoftware.Steam/.local/share/Steam",
             ".var/app/com.valvesoftware.Steam/.steam/steam", "snap/steam/common/.local/share/Steam")]
    result = set()
    for root in roots:
        for folder in ("steamapps", "config"):
            watch(root / folder)
            try:
                text = read(root / folder / "libraryfolders.vdf", 2**20)
            except OSError:
                continue
            for value in re.findall(r'(?im)^\s*"(?:path|\d+)"\s*"(/[^"\r\n]{1,4096})"', text)[:128]:
                result.add(Path(value.replace("\\\\", "\\")))
    return sorted({p.resolve() for p in roots + list(result) if p.is_dir()})


def member(folder, name):
    if not isinstance(name, str) or not name or len(name) > 512 or "\0" in name:
        return None
    parts = Path(name.replace("\\", "/"))
    if parts.is_absolute() or ".." in parts.parts:
        return None
    path = folder
    for part in parts.parts:
        path /= part
        if path.is_symlink():
            return None
    return path if path.suffix.lower() in FORMATS and regular(path) else None


def project(folder):
    try:
        doc = json.loads(read(folder / "project.json", 262144))
        if not isinstance(doc, dict):
            raise ValueError
    except (ValueError, OSError, RecursionError):
        doc = {}
    title = doc.get("title")
    title = title if isinstance(title, str) else folder.name
    kind = str(doc.get("type", "")).lower()
    media = member(folder, doc.get("file")) if kind in ("video", "image") else None
    preview = member(folder, doc.get("preview")) or member(folder, "preview.jpg")
    if kind == "scene" and (regular(folder/"scene.pkg") or regular(folder/"scene.json")):
        return title, None, preview, kind, scene_options(doc)
    reason = "webProject" if kind == "web" else "appProject" if kind == "application" else "missingMedia"
    return title, media, preview, "nativeMedia" if media else reason, []


def fingerprint(path):
    info = regular(path) if path else None
    return f"{path}:{info.st_ino}:{info.st_size}:{info.st_mtime_ns}" if info else "-"


def scene_options(doc):
    general = doc.get("general")
    fields = general.get("properties") if isinstance(general, dict) else None
    if not isinstance(fields, dict):
        return []
    result = []
    for name, spec in fields.items():
        if not re.fullmatch(r"[a-zA-Z][a-zA-Z0-9_]{0,47}", name) or not isinstance(spec, dict):
            continue
        if name in ("constructor", "prototype"):
            continue
        kind, value = spec.get("type"), spec.get("value")
        if kind == "bool" and isinstance(value, bool):
            result.append(dict(name=name, value=value))
        elif kind == "slider":
            low, high = spec.get("min"), spec.get("max")
            if (all(type(v) in (float, int) and -100000 <= v <= 100000 for v in (low, high, value))
                    and low <= value <= high and low < high):
                result.append(dict(name=name, value=value, low=low, high=high))
        if len(result) == 12:
            break
    return result


def backend(roots):
    binary = next((p for p in (Path("/usr/bin/linux-wallpaperengine"),
                               Path("/usr/local/bin/linux-wallpaperengine"))
                   if p.is_file() and os.access(p, os.X_OK)), None)
    assets = next((p for root in roots for p in [root/"steamapps/common/wallpaper_engine/assets"]
                   if p.is_dir()), None)
    return binary, assets


def scene_revision(folder):
    return key("".join(fingerprint(folder/name) for name in ("project.json","scene.pkg","scene.json")))


def scene_command(roots, uid, revision, screen, fps, fit, values, runtime, display):
    if (not re.fullmatch(r"[A-Za-z0-9_.-]{1,100}", screen) or screen.startswith("-")
            or not re.fullmatch(r"wayland-[0-9]+", display) or not runtime.is_absolute()
            or fit not in ("fit", "cover", "stretch") or fps not in (15, 24, 30, 60)
            or not isinstance(values, dict)):
        raise ValueError("invalid scene options")
    binary, assets = backend(roots)
    if not binary or not assets:
        raise ValueError("renderer or assets missing")
    for root in roots:
        for folder in (root/"steamapps/workshop/content/431960").glob("*"):
            if (key(folder) != uid or not re.fullmatch("[0-9]{1,20}", folder.name)
                    or folder.is_symlink() or not folder.is_dir() or scene_revision(folder) != revision):
                continue
            _, _, _, kind, fields = project(folder)
            if kind != "scene":
                raise ValueError("not a scene")
            # No Steam home, network, audio server, or shell interpolation. Only the
            # compositor socket, rendering devices and read-only project data.
            cmd = ["/usr/bin/bwrap", "--unshare-all", "--die-with-parent", "--new-session",
                   "--clearenv", "--ro-bind", "/usr", "/usr", "--symlink", "usr/lib", "/lib",
                   "--symlink", "usr/lib", "/lib64", "--symlink", "usr/bin", "/bin",
                   "--proc", "/proc", "--dev", "/dev", "--dev-bind", "/dev/dri", "/dev/dri",
                   "--ro-bind", "/sys", "/sys", "--tmpfs", "/tmp", "--dir", "/tmp/home",
                   "--perms", "0700", "--dir", "/run/user", "--ro-bind", str(runtime/display),
                   "/run/user/wayland-0", "--setenv", "WAYLAND_DISPLAY", "wayland-0",
                   "--setenv", "XDG_SESSION_TYPE", "wayland", "--setenv", "XDG_RUNTIME_DIR", "/run/user",
                   "--setenv", "HOME", "/tmp/home", "--setenv", "PATH", "/usr/bin",
                   "--ro-bind", str(assets), "/assets", "--ro-bind", str(folder), "/project",
                   str(binary), "--assets-dir", "/assets", "--silent", "--no-audio-processing",
                   "--fps", str(fps), "--scaling", "fill" if fit == "cover" else fit,
                   "--screen-root", screen, "--bg", "/project"]
            for field in fields:
                name = field["name"]
                if name not in values:
                    continue
                value = values[name]
                if "low" in field:
                    if type(value) not in (int, float) or not field["low"] <= value <= field["high"]:
                        raise ValueError("slider outside project limits")
                elif not isinstance(value, bool):
                    raise ValueError("invalid toggle")
                cmd.extend(["--set-property", name+"="+json.dumps(value)])
            return cmd
    raise ValueError("project missing or changed")


def workshop_status(roots, rows):
    if any(row["origin"] == "steam" for row in rows.values()):
        return ""
    if not roots:
        return "steamMissing"
    if not any(regular(root / "steamapps/appmanifest_431960.acf") for root in roots):
        return "engineMissing"
    return "workshopEmpty"


def scan(steam, watch=lambda path: None, *, roots=None):
    items = {}

    def add(origin, title, source, media, preview=None):
        uid = key(source)
        ext = media.suffix.lower() if media else ""
        kind = ("still" if FORMATS[ext].endswith("_pipe") else "motion") if ext else "unsupported"
        revision = key(fingerprint(media) + fingerprint(preview) + "v2")
        clean = re.sub(r"[\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069\ud800-\udfff]", "", title[:120])
        items[uid] = dict(uid=uid, title=clean.strip() or source.name[:80], origin=origin,
                          kind=kind, ext=ext[1:].upper(), rev=revision,
                          modified=int(source.stat().st_mtime), media=media, poster=preview or media)

    watch(THEME.parent.parent)
    for origin, folder in (("local", LOCAL), ("theme", THEME)):
        watch(folder)
        for parent, dirs, files in os.walk(folder):
            watch(Path(parent))
            dirs[:] = [] if origin == "theme" else [d for d in dirs if not d.startswith(".")]
            for name in sorted(files):
                path = Path(parent) / name
                if path.suffix.lower() in FORMATS and not name.startswith(".") and regular(path):
                    try:
                        add(origin, path.stem, path.resolve(), path)
                    except OSError:
                        continue
                    if len(items) >= LIMIT:
                        return items
    if steam:
        if roots is None:
            roots = libraries(watch)
        binary, assets = backend(roots)
        for root in roots:
            watch(root / "steamapps")
            base = root / "steamapps/workshop/content/431960"
            watch(base)
            if not base.is_dir():
                continue
            for folder in base.iterdir():
                if not re.fullmatch("[0-9]{1,20}", folder.name) or folder.is_symlink() or not folder.is_dir():
                    continue
                watch(folder)
                try:
                    title, media, preview, item_type, fields = project(folder)
                    for path in (media, preview):
                        if path:
                            watch(path.parent)
                    add("steam", title, folder, media, preview)
                    row = items[key(folder)]
                    row["compat"] = item_type
                    if item_type == "scene":
                        row.update(ext="SCENE", sceneRev=scene_revision(folder), fields=fields)
                        if binary and assets:
                            row["kind"] = "scene"
                        else:
                            row["compat"] = "noRenderer" if not binary else "noAssets"
                except OSError:
                    continue
                if len(items) >= LIMIT:
                    return items
    return items


class Render:
    def __init__(self):
        self.lock = threading.Lock()
        self.child = None
        self.cancelled = False

    def cancel(self):
        with self.lock:
            self.cancelled = True
            if self.child:
                self.child.kill()

    def run(self, cmd, source, output, timeout):
        with self.lock:
            if self.cancelled:
                raise ValueError
            self.child = subprocess.Popen(cmd, stdin=source, stdout=output, stderr=subprocess.DEVNULL)
        with self.child as child:
            try:
                data, _ = child.communicate(timeout=timeout)
            except subprocess.TimeoutExpired:
                child.kill()
                raise
            if child.returncode:
                raise subprocess.CalledProcessError(child.returncode, cmd)
            return data


def isolate(path, args, output, task):
    # Pin one regular input. The decoder gets neither the library nor a network.
    with os.fdopen(os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK), "rb") as f:
        if not stat.S_ISREG(os.fstat(f.fileno()).st_mode):
            raise ValueError
        cmd = ["bwrap", "--die-with-parent", "--unshare-all", "--new-session",
               "--clearenv", "--ro-bind", "/usr", "/usr", "--symlink", "usr/lib", "/lib",
               "--symlink", "usr/lib", "/lib64", "--dev", "/dev", "--ro-bind", "/proc/self/fd/0",
               "/input", "/usr/bin/" + args[0], "-v", "error", "-protocol_whitelist", "file",
               "-f", FORMATS[path.suffix.lower()], "-threads", "2", "-i", "/input", *args[1:]]
        return task.run(cmd, f, output, 180 if "libx264" in args else 12)


def prepare(row, mode, rate=0, task=None):
    task = task or Render()
    path = row["poster" if mode == "thumb" else "media"]
    if not path or mode not in ("thumb", "play"):
        raise ValueError
    movie = mode == "play" and row["kind"] == "motion"
    rate = max(0, min(120, int(rate))) if movie else 0
    stem = CACHE / f"{row['rev']}-{mode}-{rate}"
    dest = stem.with_suffix(".mp4" if movie else ".jpg")
    meta = stem.with_suffix(".json")
    if regular(dest) and regular(meta):
        try:
            cached = json.loads(read(meta,4096))
            if (isinstance(cached,dict) and cached.get("url") == dest.as_uri()
                    and all(isinstance(cached.get(k),int) and 0 < cached[k] <= 50000000 for k in ("width","height"))):
                dest.touch()
                return cached
        except (ValueError, RecursionError):
            pass
    info = json.loads(isolate(path, ["ffprobe", "-show_entries",
                      "stream=codec_type,width,height:stream_side_data=rotation:format=duration",
                      "-of", "json"], subprocess.PIPE, task))
    streams = info["streams"]
    video = next(s for s in streams if s["codec_type"] == "video")
    w, h = video["width"], video["height"]
    if any(abs(side.get("rotation", 0)) in (90, 270) for side in video.get("side_data_list", [])):
        w, h = h, w
    if min(w, h) <= 0 or w * h > 50000000 or (movie and float(info["format"].get("duration", 0)) > 600):
        raise ValueError
    edge = 480 if mode == "thumb" else 3840
    scale = f"scale=w='min(iw,{edge})':h='min(ih,{edge})':force_original_aspect_ratio=decrease:force_divisible_by=2"
    args = ["ffmpeg", "-map", "0:v:0", "-map_metadata", "-1", "-map_chapters", "-1",
            "-filter_threads", "2", "-threads", "3"]
    if movie:
        args += ["-map", "0:a:0?", "-ac", "2", "-c:a", "aac", "-c:v", "libx264",
                 "-preset", "veryfast", "-crf", "19", "-pix_fmt", "yuv420p", "-vf", scale,
                 "-movflags", "frag_keyframe+empty_moov+default_base_moof", "-f", "mp4"]
        if rate:
            args += ["-fpsmax", str(rate)]
    else:
        args += ["-vf", scale, "-frames:v", "1", "-q:v", "2", "-f", "mjpeg"]
    result = dict(url=dest.as_uri(), audio=movie and any(s["codec_type"] == "audio" for s in streams),
                  width=w, height=h)
    with tempfile.NamedTemporaryFile(dir=CACHE, prefix=".render-", delete_on_close=False) as tmp:
        isolate(path, [*args, "pipe:1"], tmp, task)
        if not tmp.tell():
            raise ValueError
        os.replace(tmp.name, dest)
    with tempfile.NamedTemporaryFile(dir=CACHE, prefix=".render-", delete_on_close=False) as tmp:
        tmp.write(json.dumps(result).encode())
        tmp.flush()
        os.replace(tmp.name, meta)
    if movie:
        trim_cache()
    return result


output_lock = threading.Lock()


def emit(**message):
    with output_lock:
        print(json.dumps(message, separators=(",", ":")), flush=True)


def render(row, request, task):
    try:
        if not row or row["rev"] != request["rev"]:
            raise ValueError
        result = prepare(row, request["mode"], request["rate"], task)
        emit(done=request, result=result)
    except (OSError, ValueError, KeyError, StopIteration, subprocess.SubprocessError):
        emit(done=request, result=None if task.cancelled else {"failed": True})


class Watches:
    lib = ctypes.CDLL(None)

    def __init__(self):
        self.fd = self.lib.inotify_init1(os.O_NONBLOCK | os.O_CLOEXEC)
        if self.fd < 0:
            raise OSError
        self.paths = set()

    def add(self, path):
        while not path.is_dir() and path != path.parent:
            path = path.parent
        if path not in self.paths:
            self.paths.add(path)
            if self.lib.inotify_add_watch(self.fd, os.fsencode(path), 0xfc8) < 0:
                emit(error="watch")


def trim_cache():
    entries = []
    for path in CACHE.iterdir():
        info = regular(path)
        if not info:
            continue
        if path.name.startswith(".render-") and time.time() - info.st_mtime > 600:
            path.unlink(missing_ok=True)
        elif re.fullmatch(r"[0-9a-f]{32}-(thumb|play)-\d+\.(jpg|mp4)", path.name):
            entries.append((info.st_mtime_ns, path, info.st_size))
    size = 0
    for _, path, length in sorted(entries, reverse=True):
        size += length
        if size > 2 * 1024**3:
            path.unlink(missing_ok=True)
            path.with_suffix(".json").unlink(missing_ok=True)


def main():
    os.umask(0o077)
    CACHE.mkdir(parents=True, exist_ok=True)
    resource.setrlimit(resource.RLIMIT_FSIZE, (1024**3, 1024**3))
    resource.setrlimit(resource.RLIMIT_AS, (3 * 1024**3, 3 * 1024**3))
    trim_cache()
    watches = Watches()
    workers = ThreadPoolExecutor(max_workers=2)
    tasks = {}
    data = b""
    rows = {}
    steam = False
    deadline = None
    while True:
        timeout = None if deadline is None else max(0, deadline - time.monotonic())
        ready = select.select([0, watches.fd], [], [], timeout)[0]
        if watches.fd in ready:
            os.read(watches.fd, 65536)
            # Continuous writes in Steam's config directory must not starve scans.
            if deadline is None:
                deadline = time.monotonic() + .35
        if 0 in ready:
            chunk = os.read(0, 65536)
            if not chunk:
                return
            data += chunk
            while b"\n" in data:
                line, data = data.split(b"\n", 1)
                request = json.loads(line)
                if "scan" in request:
                    steam = request["scan"]
                    deadline = 0
                elif "cancel" in request:
                    for token, task in tasks.values():
                        if token == request["cancel"]:
                            task.cancel()
                elif "folder" in request:
                    try:
                        LOCAL.mkdir(parents=True, exist_ok=True)
                        emit(folder=LOCAL.as_uri())
                    except OSError:
                        emit(error="folderError")
                else:
                    task = Render()
                    tasks[request["mode"]] = (request["key"],task)
                    workers.submit(render, rows.get(request["uid"]), request, task)
        if deadline is not None and deadline <= time.monotonic():
            fresh = Watches()
            try:
                roots = libraries(fresh.add) if steam else []
                rows = scan(steam, fresh.add, roots=roots)
                binary, assets = backend(roots) if steam else (None, None)
                emit(engine="noRenderer" if not binary else "noAssets" if not assets else "sceneReady",
                     workshop=workshop_status(roots, rows) if steam else "",
                     rows=[{k: v for k, v in r.items() if k not in ("media", "poster")} for r in rows.values()])
            except OSError:
                emit(error="scanError")
            os.close(watches.fd)
            watches = fresh
            deadline = None


if __name__ == "__main__":
    if len(sys.argv) == 8 and sys.argv[1] == "--scene":
        uid, revision, screen, fps, options = sys.argv[2:7]
        cmd = scene_command(libraries(lambda _: None), uid, revision, screen, int(fps),
                            sys.argv[7], json.loads(options), Path(os.environ["XDG_RUNTIME_DIR"]),
                            os.environ["WAYLAND_DISPLAY"])
        os.execv(cmd[0], cmd)
    else:
        main()
