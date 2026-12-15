# Playback and measurements

Measured December 15, 2026. These are local observations, not a hardware budget or a prediction for another desktop.

## Closed gallery

Ryzen 7 7800X3D, Radeon RX 9070 XT, Mesa 26.3.1, Linux 7.3.6, Omarchy 4.6.1, Quickshell 0.3.2.r7, Qt 6.12.1, FFmpeg 9.1. The harness creates two private headless Sway outputs (1,600 × 900 at 1× and 1,920 × 1,080 at 1.25×). It starts a second test shell with a saved assignment and no gallery. One output loops a prepared 1,280 × 720, 30 FPS H.264 clip with a muted AAC track. The other is unassigned.

| Stage, GLES2 renderer | CPU, one core = 100% | End RSS |
| --- | ---: | ---: |
| Clip playing | 2.0% | 216.9 MiB |
| Lock signal asserted, paused | 0.0% | 217.0 MiB |
| Simulated fullscreen, player unloaded | 0.0% | 189.1 MiB |
| Still after unlock and playlist advance | 0.0% | 201.3 MiB |
| Reel layers released, native mode | 0.0% | 178.6 MiB |

In the same harness immediately before worker standby was added, playback measured 2.0% CPU and 230.6 MiB RSS. Standby reduced that sample by 13.7 MiB. Its tradeoff is rebuilding the catalog and probe cache on wake.

Repeating the GLES2 test after adding display profiles, window rules and diagnostics measured **2.0% CPU / 218.1 MiB** playing, **0.0% / 218.1 MiB** paused, **0.0% / 190.7 MiB** unloaded, **0.0% / 202.5 MiB** still and **0.0% / 178.7 MiB** native. The live dashboard and audio pulse were off for this run. The dashboard counts delivered video frames only while visible and samples the parent shell process, not its children. The pulse monitor is shared across enabled displays.

Each row is one five-second sample of `/proc` user + system ticks for the dedicated Quickshell **and its children**, not just the plugin. The harness takes two compositor captures 500 ms apart to check that the playing frames differ and the paused frames match. The fullscreen check injects a fullscreen client into the display model and asserts that media jobs are released. The lock signal comes from a test handler with the stock shell IPC contract, not a real login lock. RSS includes the entire Qt runtime, shared mappings counted per process and retained allocations; these figures are not unique memory, VRAM or a clean baseline. A displayed 0.0% means no measurable ticks in this interval, not zero energy. Compositor CPU, GPU utilization, power and cold encoding are not included.

**Renderer matters.** An earlier Pixman headless run reached 108.1% CPU and 305.9 MiB while playing, then 0.0% CPU paused. Qt reported an EGL image import failure and disabled hardware acceleration on that path. Using a GLES2 headless compositor with a render node eliminated that Qt warning and gave 1.6–2.0% CPU across the measured runs. Changing compositor rendering and buffer import together does not isolate the cost of decoding. The headless backend still logged a DRM FD diagnostic; the captures verified output, not zero-copy transfer or hardware decoder selection. The isolated session has a private PipeWire daemon and no Hyprland IPC.

`tests/library_test.py` measured **112 ms** to enumerate 5,000 differently named hard links to one WebM on temporary storage, without generating thumbnails. A warm `prepare` call returning the cached poster took **0.30 ms**. These measure the Python functions, not UI latency, cold disks, 5,000 independent decodes or Steam metadata parsing.

## First selection and playback

Nine local Workshop H.264 MP4s played twice in the gallery with no cached MP4 created. From selection to Qt reporting video and a nonempty video output rectangle, the final run measured **145 ms median** (107–437 ms) on the first pass and **84 ms median** (46–247 ms) on repeat. This includes selection coalescing and player startup. It does not measure physical display latency or guarantee a cold OS file cache. The gallery samples at source FPS even if the desktop profile requires a lower rate.

In an earlier cold-cache test with a 40.3-second 3840 × 2160 H.264 MP4 at 30 FPS, isolated metadata inspection took 68 ms. Repackaging without video encoding took 0.19 s, compared with 13.9 s for the previous full conversion. Lowering the cap to 15 FPS required encoding and took 5.8 s with VA-API on this machine. These are preparation times for one clip, excluding UI, poster extraction, queueing and player startup.

## Why this renderer

Omarchy's stock background service and [OWE](https://github.com/omacom/owe) coordinate a single native selection, lock poster and transitions. Changing that link cannot express independent display queues. [Hyprpaper](https://github.com/hyprwm/hyprpaper) is useful for stills, [mpvpaper](https://github.com/GhostNaN/mpvpaper) can host video, and [linux-wallpaperengine](https://github.com/Almamu/linux-wallpaperengine) targets more complex projects with additional runtime and asset requirements. None is bundled. Using the existing Qt scene graph and layer shell keeps scaling, preview and playback on the same code path without taking ownership of the native renderer.

- One input-transparent bottom layer per assigned output, with no continuous animation clock for stills. Quickshell removes disconnected screen instances. Lock, reported DPMS-off, fullscreen on the corresponding active workspace and optional UPower battery state pause playback and rotation. These are event-driven, not pixel-level occlusion detection. Eco and Balanced also pause on maximization, complete geometric coverage and idle. Fullscreen releases native video players in both profiles. Window rectangles cannot report opacity or reliably capture every resize.
- No separate startup unit. The gallery is unloaded on close. When a wallpaper is assigned the Python helper drops its thread pool and catalog after the gallery closes and jobs settle. It waits in `select` for relevant filesystem events or requests. With the gallery closed and no active assignments, the helper exits. A single repeating timer per rotating output runs only when needed.
- The grid virtualizes delegates and requests 480-pixel stills. The worker debounces filesystem events for 350 ms and runs at most one poster, one metadata inspection and one playback preparation concurrently. Changing selections cancels obsolete inspections and playback jobs. An active desktop request continues after the gallery closes. The cache key includes source location, inode, size, nanosecond modification time and preparation variant.
- Bubblewrap isolates probes and conversions. Qt can play checked original H.264 MP4s directly inside the shell. Other clips use CPU conversion by default or opt-in VA-API encoding. Limits include a 12-second probe/still or stream copy timeout, 180-second encoding timeout per attempt, 1 GiB output limit and 3 GiB address-space limit per process. Large or complex clips can fail even below ten minutes. The media cache is trimmed toward 2 GiB at worker startup and after a new clip. Thumbnails and temporary output can exceed that target between trims.
- Qt Multimedia can use hardware decoding when available. The FPS control limits the prepared stream, accounting for playback speed, not the compositor refresh rate. Changing the cap can require another encode. A paused clip retains its decoder and frame to resume quickly. An unloaded clip drops both, with a temporary second player used during crossfades. Multiple outputs playing the same clip still have separate players; mute where appropriate.

## Reproduce

From the repository root with the dependencies listed in the README:

```sh
node tests/model.test.cjs
python -B tests/library_test.py
BENCH=1 python -B tests/smoke.py
PREVIEW=fixtures python -B tests/smoke.py
# Pick the render node corresponding to your own GPU:
WLR_RENDER_DRM_DEVICE=/dev/dri/renderD128 RENDERER=gles2 BENCH=1 python -B tests/smoke.py
```

The smoke test starts a private compositor, PipeWire daemon and keyboard, renders the real overlay, drives navigation and search, applies media to both outputs, exercises favorites, rotation, zoom, brightness, a palette change, restore and teardown. Set `CAPTURE` to an existing directory to retain PNG captures, or `THEME` to an Omarchy theme directory to change the initial palette. Tests generate original fixtures; they never need a Steam account.

`tests/install.py` uses the installed Omarchy add/update/remove scripts against a temporary git origin and home, **stubbing only shell IPC**. Library tests cover native, Flatpak and additional Steam library layouts, events, malformed and markup-shaped data, invalid and linked media, real image/GIF/WebM conversion, audio detection and an FPS cap.

## Remaining release checks

The test harness uses a local weather response and a sandbox mount probe. Verify actual scene output with a compatible renderer and trusted assets. Verify a real reboot, Hyprland fullscreen events and physical output hotplug/DPMS, locking and battery transitions, audible playback, native OWE video coexistence, and real authorized Steam downloads/removals. The private compositor and local fixtures do not establish those results. Compare integrated GPU/VRAM and battery behavior on target hardware; a working Qt video backend on this machine does not guarantee the same acceleration elsewhere.
