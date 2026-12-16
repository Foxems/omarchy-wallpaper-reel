import json
import os
from pathlib import Path
import select
import socket
import subprocess
import sys
import tempfile
import time
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import library as lib


class Library(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.home = lib.HOME = Path(temp.name)
        lib.THEME = self.home/"theme"
        lib.LOCAL = self.home/"Pictures/Wallpapers"
        lib.LOCAL.mkdir(parents=True)
        lib.CACHE = self.home/"cache"
        lib.CACHE.mkdir()
        self.clip = lib.LOCAL/"a #%.webm"
        subprocess.run(["ffmpeg", "-loglevel", "error", "-f", "lavfi", "-i",
                        "testsrc2=duration=1:size=320x180:rate=60", "-f", "lavfi", "-i",
                        "sine=duration=1", self.clip], check=True)

    def test_steam(self):
        flat = self.home/".var/app/com.valvesoftware.Steam/.local/share/Steam"
        external = self.home/"Steam drive"
        for root in (flat, external, self.home/".local/share/Steam"):
            folder = root/"steamapps/workshop/content/431960/123"
            folder.mkdir(parents=True)
            os.link(self.clip,folder/"video.webm")
            (folder/"project.json").write_text(json.dumps(dict(type="video", file="video.webm",
                                               title='<img src="https://example.invalid/">'+"A"*300)))
        (flat/"steamapps/libraryfolders.vdf").write_text(f'"1" {{\n "path" "{external}"\n}}')
        self.assertEqual(len(lib.scan(False)),1)
        items = [r for r in lib.scan(True).values() if r["origin"]=="steam"]
        self.assertEqual(len(items),3)
        self.assertTrue(all(r["kind"]=="motion" and len(r["title"])<=120 for r in items))
        for path in Path(lib.__file__).parent.glob("*.qml"):
            if path.name == "Label.qml":
                self.assertIn("textFormat: Text.PlainText",path.read_text())
            else:
                self.assertNotRegex(path.read_text(),r"\bText\s*\{")
        (folder/"link.mp4").symlink_to(self.clip)
        for kind, name in [("scene","video.webm"),("application","video.webm"),
                           ("web","video.webm"),("video","link.mp4"),("video","../video.webm"),
                           ("video",str(self.clip)),("video","file:///etc/passwd")]:
            (folder/"project.json").write_text(json.dumps(dict(type=kind,file=name,preview=name)))
            self.assertIsNone(lib.project(folder)[1])
        (folder/"project.json").write_bytes(b"{"*3000)
        self.assertIsNone(lib.project(folder)[1])

    def test_cache_cleanup(self):
        old, active, recent = [lib.CACHE/(c*32+"-thumb-0.jpg") for c in "abc"]
        for path in (old, active, recent):
            path.write_bytes(b"image")
            path.with_suffix(".json").write_bytes(b"{}")
        for path in (old, active):
            os.utime(path,(1,1))
            os.utime(path.with_suffix(".json"),(1,1))
        link = lib.CACHE/("d"*32+"-play-0.mp4")
        link.symlink_to(self.clip)
        keep = {"b"*32}
        self.assertEqual(lib.trim_cache("size"),21)
        self.assertEqual(lib.trim_cache("old",keep),14)
        self.assertFalse(old.exists() or old.with_suffix(".json").exists())
        self.assertEqual(lib.trim_cache("clear",keep),7)
        self.assertTrue(active.exists() and link.is_symlink() and self.clip.exists())

    def test_recoverable_errors(self):
        row = next(iter(lib.scan(False).values()))
        for exc, reason in [(lib.MediaLimit(), "mediaLimit"), (PermissionError(), "mediaPermission"),
                            (subprocess.TimeoutExpired("ffmpeg", 12), "mediaTimeout")]:
            with patch.object(lib, "prepare", side_effect=exc), patch.object(lib, "emit") as messages:
                lib.render(row,dict(mode="play",rev=row["rev"],key="test",rate=0),lib.Render())
                self.assertEqual(messages.call_args.kwargs["result"]["reason"],reason)

    def test_scene_discovery_is_metadata_only(self):
        apps = self.home/".local/share/Steam/steamapps"
        base = apps/"workshop/content/431960"
        for number in range(32):
            folder = base/str(number)
            folder.mkdir(parents=True)
            (folder/"project.json").write_text('{"type":"scene"}')
            with (folder/"scene.pkg").open("wb") as package:
                package.truncate(900 * 1024**2)
        with patch.object(lib, "backend", return_value=(True,True)), patch.object(
                lib, "scene_revision", side_effect=AssertionError("automatic scene hash")):
            for _ in range(2):
                rows = lib.scan(True)
                self.assertEqual(sum(r.get("deferred", False) for r in rows.values()),32)
                self.assertFalse(any("sceneRev" in r for r in rows.values()))
                (folder/"scene.pkg").write_bytes(b"updated")
        # Only the requested project is read, in a standalone process.
        env = dict(os.environ, HOME=str(self.home))
        cmd = [sys.executable,"-I",lib.__file__,"--verify-scene",lib.key(folder)]
        result = subprocess.check_output(cmd,env=env,timeout=5,text=True)
        self.assertEqual(result.strip(),lib.scene_revision(folder))
        (folder/"link").symlink_to(self.clip)
        failed = subprocess.run(cmd,env=env,timeout=5,stdout=subprocess.PIPE)
        self.assertNotEqual(failed.returncode,0)
        self.assertEqual(failed.stdout,b"")

    def test_scene_backend(self):
        apps = self.home/".local/share/Steam/steamapps"
        folder = apps/"workshop/content/431960/123"
        folder.mkdir(parents=True)
        doc = {"type":"Scene","general":{"properties":{
            "bloom":{"type":"bool","value":False},
            "speed":{"type":"slider","value":1,"min":0,"max":2},
            "mode":{"type":"combo","value":2,"options":[{"value":2},{"value":4}]},
            "--bad":{"type":"bool","value":True},
            "html":{"type":"textinput","value":"<img src=x>"}}}}
        meta = folder/"project.json"
        meta.write_text(json.dumps(doc))
        (folder/"scene.pkg").write_bytes(b"fixture")
        asset = folder/"materials/texture.bin"
        asset.parent.mkdir()
        asset.write_bytes(b"original")
        assets = apps/"common/wallpaper_engine/assets"
        assets.mkdir(parents=True)
        uid = lib.key(folder)
        with patch.object(lib,"backend",return_value=(None,None)):
            self.assertEqual(lib.scan(True)[uid]["compat"],"noRenderer")
        with patch.object(lib,"backend",return_value=(Path("/usr/bin/linux-wallpaperengine"),assets)):
            row = lib.scan(True)[uid]
            revision = lib.verify_scene([apps.parent],uid)
            self.assertEqual(row["kind"],"scene")
            self.assertEqual([x["name"] for x in row["fields"]],["bloom","speed","mode"])
            def command(values, screen="DP-1"):
                stage = Path(tempfile.mkdtemp(dir=self.home))/"project"
                return lib.scene_command([apps.parent],uid,revision,screen,30,"cover",
                                         values,self.home,"wayland-1",stage)
            cmd = command({"speed":1.5,"bloom":True,"--bad":123})
            self.assertEqual(cmd[-4:],["--set-property","bloom=true","--set-property","speed=1.5"])
            self.assertIn("--unshare-all",cmd)
            self.assertIn("--silent",cmd)
            self.assertIn("--bg",cmd)
            self.assertEqual(command({"mode":4})[-1],"mode=4")
            with self.assertRaises(ValueError):
                command({"mode":3})
            self.assertNotIn(str(folder),cmd)
            stamp = asset.stat()
            asset.write_bytes(b"modified")
            os.utime(asset, ns=(stamp.st_atime_ns,stamp.st_mtime_ns))
            self.assertNotEqual(lib.verify_scene([apps.parent],uid),revision)
            with self.assertRaisesRegex(ValueError,"scene changed"):
                command({})
            # Exercise the actual namespace setup with a local probe instead of
            # requiring the optional engine, downloaded content or a compositor.
            with socket.socket(socket.AF_UNIX) as wayland:
                wayland.bind(str(self.home/"wayland-1"))
                probe = cmd[:cmd.index("/usr/bin/linux-wallpaperengine")]
                subprocess.run(probe+["/usr/bin/python3","-I","-c",
                    "from pathlib import Path; assert Path('/project/scene.pkg').is_file(); "
                    "assert Path('/project/materials/texture.bin').read_bytes() == b'original'; "
                    "assert Path('/run/user/wayland-0').is_socket(); "
                    "assert not Path('/home').exists()"], check=True, timeout=5)
            asset.write_bytes(b"original")
            with self.assertRaises(ValueError):
                command({"speed":99})
            with self.assertRaises(ValueError):
                command({}, "--help")
            (folder/"new-asset").write_bytes(b"extra")
            with self.assertRaisesRegex(ValueError,"scene changed"):
                command({})
            (folder/"external").symlink_to(self.clip)
            with self.assertRaises(ValueError):
                lib.verify_scene([apps.parent],uid)
            with self.assertRaises(ValueError):
                command({})
            meta.write_text('{"type":"web"}')
            with self.assertRaises(ValueError):
                command({})
            self.assertEqual(lib.scan(True)[uid]["kind"],"unsupported")

    def test_mp4_is_reencoded_for_preview_and_playback(self):
        path = self.clip.with_suffix(".mp4")
        subprocess.run(["ffmpeg","-v","error","-i",self.clip,"-r","30","-c:v","libx264",
                        "-pix_fmt","yuv420p","-c:a","aac",path],check=True)
        row = lib.scan(False)[lib.key(path)]
        details = lib.prepare(row,"inspect")
        self.assertEqual(details, {"audio":True,"width":320,"height":180})
        self.assertFalse(list(lib.CACHE.iterdir()))
        bad_cover = self.home/"cover.jpg"
        bad_cover.write_bytes(b"bad")
        with patch.object(lib,"emit") as messages:
            lib.render(dict(row,poster=bad_cover),dict(mode="thumb",rev=row["rev"],key="thumb",rate=0),lib.Render())
            self.assertTrue(messages.call_args.kwargs["result"]["url"].endswith(".jpg"))
        legacy = lib.CACHE/(row["rev"]+"-play-30.mp4")
        legacy.write_bytes(b"old remux")
        legacy.with_suffix(".json").write_text(json.dumps(dict(details,url=legacy.as_uri(),method="copy")))
        sample = lib.Render()
        sample.sample = True
        with patch.object(lib,"isolate",wraps=lib.isolate) as isolated:
            preview = lib.prepare(row,"play",30,sample)
            playback = lib.prepare(row,"play",30)
            self.assertEqual(isolated.call_count,2)
            for call in isolated.call_args_list:
                self.assertIn("libx264",call.args[1])
                self.assertNotIn("copy",call.args[1])
        self.assertNotEqual(preview["url"],playback["url"])
        for result in (preview, playback):
            self.assertTrue(result["url"].startswith(lib.CACHE.as_uri()+"/"))
            self.assertEqual(result["method"],"encode")
            self.assertNotEqual(result["url"],legacy.as_uri())
        self.assertFalse(preview["audio"])
        self.assertTrue(playback["audio"])
        with patch.object(lib,"isolate",side_effect=AssertionError("unexpected subprocess")):
            self.assertEqual(lib.prepare(row,"play",30),playback)
        task = lib.Render()
        task.token = "sample"
        with patch.object(lib,"emit") as messages:
            self.assertEqual(lib.prepare(row,"play",15,task)["method"],"encode")
            self.assertTrue(any(c.kwargs.get("progress") == "sample" for c in messages.call_args_list))

    def test_probe_cache_invalidates_on_change(self):
        path = self.home/"movie.mp4"
        path.write_bytes(b"not an mp4")
        with patch.object(lib, "probe", return_value=({},1)) as probe:
            lib.movie_info(path, lib.Render())
            lib.movie_info(path, lib.Render())
            path.write_bytes(b"changed")
            lib.movie_info(path, lib.Render())
            self.assertEqual(probe.call_count, 2)

    def test_gpu_fallback(self):
        row = lib.scan(False)[lib.key(self.clip)]
        task = lib.Render()
        task.gpu = True
        original = lib.isolate
        attempts = []
        def conversion(path, args, out, task, *, device=None):
            if device:
                attempts.append(device)
                out.write(b"partial output")
                raise subprocess.CalledProcessError(1,args)
            return original(path,args,out,task)
        with patch.object(lib,"isolate",side_effect=conversion), \
                patch.object(Path,"glob",return_value=[Path("/dev/null")]):
            result = lib.prepare(row,"play",24,task)
        self.assertEqual(attempts,["/dev/null"])
        self.assertEqual(result["method"],"encode")
        self.assertEqual(next(lib.CACHE.glob("*.mp4")).read_bytes()[4:8],b"ftyp")

    def test_prepare(self):
        row = next(iter(lib.scan(False).values()))
        self.assertTrue(lib.prepare(row,"play",15)["audio"])
        output = next(lib.CACHE.glob("*.mp4"))
        fps = subprocess.check_output(["ffprobe","-v","error","-select_streams","v",
            "-show_entries","stream=avg_frame_rate","-of","csv=p=0",output])
        self.assertEqual(fps.strip(),b"15/1")
        lib.prepare(row,"thumb")
        warm = time.perf_counter()
        lib.prepare(row,"thumb")
        print("warm thumbnail ms",round((time.perf_counter()-warm)*1000,2))
        self.clip.write_bytes(b"invalid")
        changed = next(iter(lib.scan(False).values()))
        self.assertNotEqual(changed["rev"],row["rev"])
        with self.assertRaises(subprocess.CalledProcessError):
            lib.prepare(changed,"play")

    def test_events(self):
        env = dict(os.environ, HOME=str(self.home), XDG_CACHE_HOME=str(lib.CACHE))
        p = subprocess.Popen([sys.executable,"-I",lib.__file__], env=env,
                             stdin=subprocess.PIPE, stdout=subprocess.PIPE)
        def count(status=""):
            self.assertTrue(select.select([p.stdout],[],[],4)[0])
            reply = json.loads(p.stdout.readline())
            self.assertEqual(reply["workshop"], status)
            return len(reply["rows"])
        def standby():
            p.stdin.write(b'{"standby":true}\n')
            p.stdin.flush()
            for _ in range(100):
                if b"--standby" in Path(f"/proc/{p.pid}/cmdline").read_bytes():
                    return
                time.sleep(.01)
            self.fail("worker did not enter standby")
        with p:
            p.stdin.write(b'{"scan":true}\n')
            p.stdin.flush()
            self.assertEqual(count("steamMissing"),1)
            apps = self.home/".local/share/Steam/steamapps"
            apps.mkdir(parents=True)
            self.assertEqual(count("engineMissing"),1)
            standby()
            (apps/"appmanifest_42.acf").touch()
            self.assertFalse(select.select([p.stdout],[],[],.65)[0])
            (apps/"appmanifest_431960.acf").touch()
            self.assertEqual(count("workshopEmpty"),1)
            folder = apps/"workshop/content/431960/5"
            folder.mkdir(parents=True)
            metadata = folder/"project.json"
            metadata.write_text("{}")
            self.assertEqual(count(),2)
            metadata.write_text('{"title":"Updated"}')
            self.assertEqual(count(),2)
            folder.rename(folder.with_name("disabled"))
            self.assertEqual(count("workshopEmpty"),1)

    def test_wake_for_playback(self):
        env = dict(os.environ, HOME=str(self.home), XDG_CACHE_HOME=str(lib.CACHE))
        with subprocess.Popen([sys.executable,"-I",lib.__file__], env=env,
                              stdin=subprocess.PIPE, stdout=subprocess.PIPE) as p:
            p.stdin.write(b'{"scan":false}\n')
            p.stdin.flush()
            row = json.loads(p.stdout.readline())["rows"][0]
            p.stdin.write(b'{"standby":true}\n')
            p.stdin.flush()
            time.sleep(.2)
            request = dict(mode="inspect", key="check", rate=0, uid=row["uid"], rev=row["rev"])
            p.stdin.write(json.dumps(request).encode()+b"\n")
            p.stdin.flush()
            self.assertIn("rows", json.loads(p.stdout.readline()))
            self.assertTrue(select.select([p.stdout],[],[],4)[0])
            self.assertEqual(json.loads(p.stdout.readline())["result"]["width"],320)

    def test_animation_and_stills(self):
        for ext in ("gif","webp","png","jpg"):
            path = lib.LOCAL/("example."+ext)
            subprocess.run(["ffmpeg","-v","error","-i",self.clip,"-frames:v",
                            "5" if ext=="gif" else "1",path],check=True)
            row = lib.scan(False)[lib.key(path)]
            self.assertTrue(lib.prepare(row,"play")["url"].endswith("mp4" if ext=="gif" else "jpg"))

    def test_large(self):
        for i in range(4999):
            os.link(self.clip,lib.LOCAL/f"{i}.mp4")
        start = time.perf_counter()
        self.assertEqual(len(lib.scan(False)),5000)
        print("5000 files scan ms",round((time.perf_counter()-start)*1000))
        self.assertFalse(list(lib.CACHE.iterdir()))


if __name__ == "__main__":
    unittest.main()
