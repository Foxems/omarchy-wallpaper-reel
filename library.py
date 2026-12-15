"""Local catalogue and isolated media preparation. One JSON message per line."""
import json
import os
import select
import struct
import sys


def changed(fd, filters):
    events = os.read(fd, 65536)
    pos = 0
    while pos < len(events):
        wd, _, _, length = struct.unpack_from("iIII", events, pos)
        pos += 16
        names = filters.get(wd)
        if not length or not names or None in names or events[pos:pos+length].rstrip(b"\0") in names:
            return True
        pos += length
    return False


# A closed gallery needs only the inotify descriptor and the request pipe.
# Delay loading the catalog, codecs' helpers and thread pool until either wakes.
resuming = __name__ == "__main__" and sys.argv[1:2] == ["--standby"]
if resuming:
    fd = int(sys.argv[2])
    os.set_inheritable(fd, False)
    filters = {int(wd): {os.fsencode(n) for n in names}
               for wd, names in json.loads(sys.argv[4]).items()}
    while True:
        ready = select.select([0, fd], [], [])[0]
        if 0 in ready or changed(fd, filters):
            break
    os.close(fd)
    del filters


from concurrent.futures import ThreadPoolExecutor
from collections import OrderedDict
import ctypes
import errno
import hashlib
from pathlib import Path
import re
import resource
import stat
import subprocess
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
            watch(root / folder / 'libraryfolders.vdf')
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
        elif kind == "combo":
            options = spec.get("options")
            if not isinstance(options, list) or not 1 <= len(options) <= 32:
                continue
            choices = [o["value"] for o in options if isinstance(o, dict)
                       and type(o.get("value")) is int and abs(o["value"]) <= 100000]
            if type(value) is int and value in choices and len(choices) == len(options):
                result.append(dict(name=name, value=value, choices=choices))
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
                if "choices" in field:
                    if type(value) is not int or value not in field["choices"]:
                        raise ValueError("invalid scene choice")
                elif "low" in field:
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
            watch(root / "steamapps/appmanifest_431960.acf")
            watch(root / "steamapps/common/wallpaper_engine/assets")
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
        self.gpu = False
        self.normalize = False
        self.rebuild = False
        self.duration = 0
        self.token = ""

    def report(self, stream):
        previous = -1
        for line in stream:
            if not line.startswith(b"out_time_us="):
                continue
            try:
                percent = int(int(line.split(b"=", 1)[1]) / (self.duration * 10000))
            except (ValueError, OverflowError):
                continue
            percent = max(0, min(percent, 99))
            if percent > previous and not self.cancelled:
                emit(progress=self.token, percent=percent)
                previous = percent

    def cancel(self):
        with self.lock:
            self.cancelled = True
            if self.child:
                self.child.kill()

    def run(self, cmd, source, output, timeout):
        with self.lock:
            if self.cancelled:
                raise ValueError
            progress = "-progress" in cmd
            self.child = subprocess.Popen(cmd, stdin=source, stdout=output,
                                          stderr=subprocess.PIPE if progress else subprocess.DEVNULL)
        with self.child as child:
            if progress:
                reporter = threading.Thread(target=self.report, args=(child.stderr,), daemon=True)
                reporter.start()
            try:
                if progress:
                    # Video bytes go straight to the cache file, only timing comes over stderr.
                    child.wait(timeout=timeout)
                    data = None
                else:
                    data, _ = child.communicate(timeout=timeout)
            except subprocess.TimeoutExpired:
                child.kill()
                raise
            finally:
                if progress:
                    reporter.join()
            if child.returncode:
                raise subprocess.CalledProcessError(child.returncode, cmd)
            return data


def isolate(path, args, output, task, *, device=None):
    # Pin one regular input. The decoder gets neither the library nor a network.
    with os.fdopen(os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK), "rb") as f:
        if not stat.S_ISREG(os.fstat(f.fileno()).st_mode):
            raise ValueError
        cmd = ["bwrap", "--die-with-parent", "--unshare-all", "--new-session",
               "--clearenv", "--ro-bind", "/usr", "/usr", "--symlink", "usr/lib", "/lib",
               "--symlink", "usr/lib", "/lib64", "--dev", "/dev", "--ro-bind", "/proc/self/fd/0",
               "/input"]
        if device:
            cmd += ["--dev-bind", device, device, "--ro-bind", "/sys", "/sys", "--proc", "/proc"]
        cmd += ["/usr/bin/" + args[0], "-v", "error", "-protocol_whitelist", "file"]
        if device:
            cmd += ["-vaapi_device", device]
        cmd += ["-f", FORMATS[path.suffix.lower()], "-threads", "2", "-i", "/input", *args[1:]]
        return task.run(cmd, f, output, 180 if device or "libx264" in args else 12)


class MediaLimit(ValueError):
    pass


def probe(path, task, movie):
    fields = ("stream=codec_type,codec_name,pix_fmt,width,height,avg_frame_rate,r_frame_rate,"
              "sample_aspect_ratio,channels:stream_side_data=rotation:format=duration")
    info = json.loads(isolate(path, ["ffprobe", "-show_entries", fields, "-of", "json"],
                              subprocess.PIPE, task))
    video = next(s for s in info["streams"] if s["codec_type"] == "video")
    audio = next((s for s in info["streams"] if s["codec_type"] == "audio"), None)
    w, h = video["width"], video["height"]
    if any(abs(side.get("rotation", 0)) in (90, 270) for side in video.get("side_data_list", [])):
        w, h = h, w
    duration = float(info.get("format", {}).get("duration", 0)) if movie else 0
    if w*h > 50000000 or duration > 600:
        raise MediaLimit
    if min(w, h) <= 0 or not 0 <= duration <= 600:
        raise ValueError
    video["tracks"] = len(info["streams"])
    return dict(width=w, height=h, audio=movie and bool(audio)), video, audio, duration


def can_copy(path, video, rate):
    # Both reported rates must fit. Unknown rates, rotation and non-square
    # pixels use the normal conversion path so caps and framing still work.
    if (path.suffix.lower() not in (".mp4", ".m4v") or video.get("codec_name") != "h264"
            or video.get("pix_fmt") != "yuv420p" or max(video["width"], video["height"]) > 3840
            or video.get("sample_aspect_ratio", "1:1") not in ("1:1", "N/A")
            or any(s.get("rotation") for s in video.get("side_data_list", []))):
        return False
    if not rate:
        return True
    try:
        for field in ("avg_frame_rate", "r_frame_rate"):
            n, d = map(int, video[field].split("/"))
            if not (d > 0 and 0 < n <= rate*d):
                return False
    except (KeyError, ValueError):
        return False
    return True


# Cache only the small metadata record. Never cache open files or frames.
_probes = OrderedDict()
_probe_lock = threading.Lock()


def movie_info(path, task):
    signature = fingerprint(path)
    if signature == "-":
        raise ValueError
    with _probe_lock:
        if signature in _probes:
            _probes.move_to_end(signature)
            return _probes[signature]
    result = probe(path, task, True)
    if fingerprint(path) != signature:
        raise ValueError
    with _probe_lock:
        _probes[signature] = result
        if len(_probes) > 128:
            _probes.popitem(last=False)
    return result


def direct_mp4(path, video, audio, duration, rate):
    # Restrict the direct Qt path to ordinary, self-contained-looking MP4s.
    # Require both a recognized file header and the isolated stream probe.
    if (duration <= 0 or video["tracks"] != 1 + bool(audio) or not can_copy(path, video, rate)
            or (audio and (audio.get("codec_name") != "aac" or audio.get("channels", 9) > 2))):
        return False
    with os.fdopen(os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK), "rb") as f:
        if not stat.S_ISREG(os.fstat(f.fileno()).st_mode):
            return False
        header = f.read(12)
    return (header[4:8] == b"ftyp" and 16 <= int.from_bytes(header[:4], "big") <= 4096
            and header[8:12] in (b"isom", b"iso2", b"iso4", b"iso5", b"iso6",
                                 b"mp41", b"mp42", b"avc1", b"M4V "))


def encode_movie(path, args, scale, tmp, task, video, audio, rate):
    mux = ["-movflags", "frag_keyframe+empty_moov+default_base_moof", "-f", "mp4", "pipe:1"]
    sound = ["-map", "0:a:0?", "-ac", "2", "-c:a", "aac"]
    if not task.normalize and can_copy(path, video, rate):
        # Rebuild the container inside Bubblewrap. Never give Qt the source
        # path, external tracks, chapters or arbitrary attachment streams.
        copy_sound = not audio or (audio.get("codec_name") == "aac" and audio.get("channels", 9) <= 2)
        tracks = ["-map", "0:a:0?", "-c:a", "copy"] if copy_sound else sound
        try:
            isolate(path, args + tracks + ["-c:v", "copy"] + mux, tmp, task)
            if tmp.tell():
                return "copy"
        except subprocess.CalledProcessError:
            if task.cancelled:
                raise
        tmp.seek(0)
        tmp.truncate()
    if task.duration >= 0.001 and task.token:
        args += ["-progress", "pipe:2", "-nostats"]
        emit(progress=task.token, percent=0)
    fps = ["-fpsmax", str(rate)] if rate else []
    if task.gpu:
        # Only conversion gets a render node. Probes, poster extraction and
        # packet copies keep the original device-free sandbox.
        for node in sorted(Path("/dev/dri").glob("renderD[0-9]*"))[:2]:
            if not node.is_char_device():
                continue
            hardware = ["-c:v", "h264_vaapi", "-qp", "21", "-vf", scale + ",format=nv12,hwupload"]
            try:
                isolate(path, args + sound + hardware + fps + mux, tmp, task, device=str(node))
                if tmp.tell():
                    return "vaapi"
            except subprocess.CalledProcessError:
                if task.cancelled:
                    raise
            tmp.seek(0)
            tmp.truncate()
    encode = ["-c:v", "libx264", "-preset", "veryfast", "-crf", "19",
              "-pix_fmt", "yuv420p", "-vf", scale]
    isolate(path, args + sound + encode + fps + mux, tmp, task)
    return "encode"


def prepare(row, mode, rate=0, task=None):
    task = task or Render()
    path = row["poster" if mode == "thumb" else "media"]
    if not path or mode not in ("thumb", "play", "inspect"):
        raise ValueError
    movie = mode != "thumb" and row["kind"] == "motion"
    rate = max(0, min(120, int(rate))) if movie else 0
    if movie:
        info, video, audio, duration = movie_info(path, task)
        if not task.normalize and direct_mp4(path, video, audio, duration, rate):
            return dict(info, url=path.as_uri(), method="direct")
        if mode == "inspect":
            return info
    variant = "normalized" if movie and task.normalize else mode
    stem = CACHE / f"{row['rev']}-{variant}-{rate}"
    dest = stem.with_suffix(".mp4" if movie else ".jpg")
    meta = stem.with_suffix(".json")
    if not task.rebuild and regular(dest) and regular(meta):
        try:
            cached = json.loads(read(meta,4096))
            if (isinstance(cached,dict) and cached.get("url") == dest.as_uri()
                    and all(isinstance(cached.get(k),int) and 0 < cached[k] <= 50000000 for k in ("width","height"))):
                if time.time() - dest.stat().st_mtime > 3600:
                    dest.touch()
                return cached
        except (ValueError, RecursionError):
            pass
    if movie:
        result = dict(info)
    else:
        result, _, _, _ = probe(path, task, False)
    result["url"] = dest.as_uri()
    edge = 480 if mode == "thumb" else 3840
    scale = f"scale=w='min(iw,{edge})':h='min(ih,{edge})':force_original_aspect_ratio=decrease:force_divisible_by=2"
    args = ["ffmpeg", "-map", "0:v:0", "-map_metadata", "-1", "-map_chapters", "-1",
            "-filter_threads", "2", "-threads", "3"]
    with tempfile.NamedTemporaryFile(dir=CACHE, prefix=".render-", delete_on_close=False) as tmp:
        if movie:
            task.duration = duration
            result["method"] = encode_movie(path, args, scale, tmp, task, video, audio, rate)
        else:
            args += ["-vf", scale, "-frames:v", "1", "-q:v", "2", "-f", "mjpeg", "pipe:1"]
            isolate(path, args, tmp, task)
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
        task.token = request["key"]
        task.gpu = request.get("gpu") is True
        task.normalize = request.get("normalize") is True
        task.rebuild = request.get("rebuild") is True
        try:
            result = prepare(row, request["mode"], request["rate"], task)
        except (ValueError, StopIteration, OSError, subprocess.SubprocessError):
            if (request["mode"] != "thumb" or not row["media"] or row["poster"] == row["media"]
                    or task.cancelled):
                raise
            # A damaged Workshop cover should not hide a playable video.
            result = prepare(dict(row,poster=row["media"]), "thumb", task=task)
        emit(done=request, result=result)
    except (OSError, ValueError, TypeError, OverflowError, KeyError, StopIteration, subprocess.SubprocessError) as exc:
        reason = "broken"
        if isinstance(exc, MediaLimit):
            reason = "mediaLimit"
        elif isinstance(exc, subprocess.TimeoutExpired):
            reason = "mediaTimeout"
        elif isinstance(exc, PermissionError):
            reason = "mediaPermission"
        elif isinstance(exc, FileNotFoundError):
            reason = "toolMissing" if exc.filename == "bwrap" else "missing"
        elif isinstance(exc, OSError) and exc.errno in (errno.ENOSPC, errno.EDQUOT):
            reason = "cacheFull"
        emit(done=request, result=None if task.cancelled else {"failed": True, "reason": reason})


class Watches:
    lib = ctypes.CDLL(None)

    def __init__(self):
        self.fd = self.lib.inotify_init1(os.O_NONBLOCK | os.O_CLOEXEC)
        if self.fd < 0:
            raise OSError
        self.paths = {}
        self.filters = {}

    def add(self, path):
        # Watch the nearest existing parent, filtering unrelated sibling writes.
        name = None
        while not path.is_dir() and path != path.parent:
            name = os.fsencode(path.name)
            path = path.parent
        if path not in self.paths:
            self.paths[path] = self.lib.inotify_add_watch(self.fd, os.fsencode(path), 0xfc8)
            if self.paths[path] < 0:
                emit(error="watch")
        # Aliases of the same Steam directory share a watch descriptor.
        self.filters.setdefault(self.paths[path], set()).add(name)


def trim_cache(mode="limit", keep=()):
    # Treat a playable file and its metadata as one LRU entry.
    entries = {}
    now = time.time()
    for path in CACHE.iterdir():
        info = regular(path)
        if not info:
            continue
        if mode == "limit" and path.name.startswith(".render-") and now - info.st_mtime > 600:
            path.unlink(missing_ok=True)
        elif re.fullmatch(r"[0-9a-f]{32}-(thumb|play|normalized)-\d+\.(jpg|mp4|json)", path.name):
            entries.setdefault(path.stem, []).append((path, info.st_mtime, info.st_size))
    def last_used(files):
        return max(modified for _, modified, _ in files)

    size = 0
    groups = entries.values()
    if mode == "limit":
        groups = sorted(groups, key=last_used, reverse=True)
    for files in groups:
        length = sum(item[2] for item in files)
        expire = mode == "old" and now-last_used(files) > 30*86400
        oversize = mode == "limit" and size+length > 2*1024**3
        if (expire or oversize or mode == "clear") and files[0][0].name[:32] not in keep:
            for path, _, _ in files:
                path.unlink(missing_ok=True)
        else:
            size += length
    return size


def main():
    os.umask(0o077)
    CACHE.mkdir(parents=True, exist_ok=True)
    resource.setrlimit(resource.RLIMIT_FSIZE, (1024**3, 1024**3))
    resource.setrlimit(resource.RLIMIT_AS, (3 * 1024**3, 3 * 1024**3))
    if not resuming:
        trim_cache()
    watches = Watches()
    workers = ThreadPoolExecutor(max_workers=3)
    tasks = {}
    data = b""
    rows = None
    steam = resuming and sys.argv[3] == "1"
    deadline = time.monotonic() + .35 if resuming else None
    while True:
        timeout = None if deadline is None else max(0, deadline - time.monotonic())
        ready = []
        if b"\n" not in data:
            ready = select.select([0, watches.fd], [], [], timeout)[0]
        if watches.fd in ready and changed(watches.fd, watches.filters):
            # Continuous writes in Steam's config directory must not starve scans.
            if deadline is None:
                deadline = time.monotonic() + .35
        if 0 in ready:
            chunk = os.read(0, 65536)
            if not chunk:
                return
            data += chunk
        if data:
            while b"\n" in data:
                line, _, rest = data.partition(b"\n")
                request = json.loads(line)
                if rows is None and "mode" in request:
                    # After standby, rebuild the index before serving queued playback.
                    deadline = 0
                    break
                data = rest
                if "standby" in request:
                    if data or deadline is not None:
                        continue
                    names = {wd: sorted(map(os.fsdecode, values)) for wd, values in watches.filters.items()
                             if None not in values}
                    payload = json.dumps(names)
                    if len(payload) > 65536:
                        continue
                    # The shell sends standby only after all jobs acknowledge completion.
                    # Keep queued events and stdin intact across the process replacement.
                    workers.shutdown(wait=True)
                    os.set_inheritable(watches.fd, True)
                    os.execv(sys.executable, [sys.executable, "-ISB", __file__, "--standby",
                                              str(watches.fd), str(int(steam)), payload])
                elif "scan" in request:
                    steam = request["scan"]
                    deadline = 0
                elif "cache" in request:
                    try:
                        emit(cacheBytes=trim_cache(request["cache"], set(request["keep"])))
                    except OSError:
                        emit(error="cacheError")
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
                if rows is None:
                    rows = {}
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
