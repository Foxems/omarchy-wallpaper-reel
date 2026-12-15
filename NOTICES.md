# Credits, rights and trust boundaries

Wallpaper Reel is independent and unofficial. It is not made, endorsed or supported by Valve, the Wallpaper Engine Team, Omarchy or Hyprland. Product names identify compatible systems only. The MIT license in this repository covers the plugin, **not** installed software or wallpapers.

## Platform and media

Reviewed December 15, 2026:

- [Steam Subscriber Agreement](https://store.steampowered.com/subscriber_agreement/english), especially §§ 2 and 6. Content is licensed, not sold. The general grant has limits including personal, non-commercial use and additional subscription rules. The UGC license to Valve is not a blanket grant to this project. Section 6.B allows additional Workshop-specific terms.
- [Steam Workshop agreement](https://steamcommunity.com/sharedfiles/workshoplegalagreement) and [Wallpaper Engine's store listing](https://store.steampowered.com/app/431960/Wallpaper_Engine/). Steam and the applicable publisher and creator terms control access. Reel does not participate in publishing, payments or subscriptions.
- [Wallpaper Engine Workshop Addendum](https://store.steampowered.com/eula/431960_eula_0) and [developer explanation](https://help.wallpaperengine.io/en/mobile/workshop.html). The addendum expressly addresses compatible **mobile** devices, including optimization for that purpose. It does not expressly authorize a third-party Linux desktop client or general transcoding. The [export FAQ](https://help.wallpaperengine.io/en/functionality/export.html) also distinguishes an interactive scene from a video.

We could not establish blanket permission for third-party desktop playback, thumbnail generation, conversion or caching of Workshop submissions. Licensing can differ by item and underlying artwork or music. Use material you created or for which you have the necessary independent permissions and applicable subscription rights. If uncertain, leave discovery off. No Steam or Wallpaper Engine code, branding, engine assets, downloaded wallpapers or third-party project previews ship here. Do not distribute the local cache. This is an engineering scope statement, not legal advice.

## Implementation and licenses

This is source-only distribution. The following are installed separately; no library, codec binary or font is bundled. License identifiers reflect this Omarchy/Arch installation, not every possible build.

| Component | Role and license |
| --- | --- |
| [Omarchy](https://github.com/omacom/omarchy) | Shell contracts, menu palette, overlay and slider components; MIT. David Heinemeier Hansson and contributors. |
| [Switchboard](https://github.com/Foxems/omarchy-switchboard) | Local `GalleryWindow.qml` (Omarchy overlay with deferred focus confirmation), `Label.qml`, `Action.qml`, `StateFile.qml` and divider adapted from the sibling MIT project. The original copyright and license are retained in `LICENSE`. |
| [Quickshell](https://quickshell.org/) | QML runtime, IPC, UPower and Hyprland integration; LGPL-3.0-only |
| [Qt 6](https://www.qt.io/licensing/open-source-lgpl-obligations) | System Qt Base, Declarative, Wayland and Multimedia modules. The installed packages list LGPL-3.0-only, GPL-3.0-only, commercial licensing and Qt exceptions. Individual files and plugins can differ. No modified Qt is shipped. |
| [Hyprland](https://hypr.land/) / [Wayland](https://wayland.freedesktop.org/) | Compositor and protocol stack; BSD-3-Clause / MIT |
| [Python](https://docs.python.org/3/license.html) | Standard-library worker; PSF-2.0 |
| [Bubblewrap](https://github.com/containers/bubblewrap) | Separate sandbox executable; LGPL-2.1-or-later |
| [FFmpeg and ffprobe](https://ffmpeg.org/legal.html) | Separate executables; installed FFmpeg package GPL-3.0-only. The system encoder includes [x264](https://www.videolan.org/developers/x264.html), packaged GPL-2.0-only. Codec and patent obligations vary by build, use and jurisdiction. |

MIT permits use in a free software stack; it does not relicense that stack. Reel uses existing QML imports and calls separate installed tools. Redistributing a combined runtime, hardware drivers or encoder build would need its own license, corresponding-source, relinking and patent review. No compatibility assertion for such a bundle is made. The developer harness calls system Sway, wtype and grim (MIT), Git (GPL-2.0-only) and librsvg (LGPL-2.1-or-later); none are runtime imports or vendored here. Shell icons are text rendered by the user's installed fonts. Banner, logo and test landscapes are original project artwork.

## Security model

- The shell plugin itself is trusted local code. Steam discovery requires opt-in. Only a fixed Workshop HTTPS URL and the user's wallpaper folder can be opened by the external-open actions.
- Project metadata reads are bounded. Titles are plain text, never QML or shell source. Project file and poster references must be relative, inside the item and free of symlink components. Regular media files are allowlisted by extension. Reel never uses project data as a command. Web and application projects are blocked.
- The worker passes an opened regular input to a fresh Bubblewrap namespace for each probe or conversion. The child has a read-only system tool tree, a minimal device tree and a single input, no host home or network, an explicit input demuxer and a file-only input protocol list. Output is written through a pipe or a temporary file descriptor. Optional VA-API conversion additionally exposes one render node, read-only sysfs and a private procfs to FFmpeg. Disabling it keeps GPU access out of the media preparation worker.
- Only isolated FFmpeg tools inspect and decode original media. Inspection returns metadata, never a playback URL. Automatic samples and full playback use separate, re-encoded cache variants; neither uses packet copying or the old video cache keys. Qt still decodes generated JPEG and H.264/AAC files inside the shell. Keep the local cache private and Qt, Bubblewrap, codecs and drivers updated.
- [linux-wallpaperengine](https://github.com/Almamu/linux-wallpaperengine) is an optional external program. Scene consent is a SHA-256 digest of the ordered project tree, including entry types, relative names, file sizes and bytes. Each launch hashes the bytes copied into a private temporary tree and requires the approved digest before binding that snapshot read-only. Symbolic links and special files are rejected. Legacy metadata approvals are invalid. The installed renderer, system libraries and separate Steam engine assets remain trusted dependencies, not part of the project digest. The renderer has GPU and Wayland access but no host network namespace or audio server. Only enable known projects from trusted authors.
- [Open-Meteo](https://open-meteo.com/) provides optional weather and sun data. Enabling this feature sends the saved coordinates to its forecast API over HTTPS. The request uses an eight-second timeout and a 16 KiB response limit. Data stays in memory and expires after 90 minutes.
- No telemetry, custom login, tokens, ownership emulation or unofficial downloads. Steam and your browser have their own policies when you choose to use them.
