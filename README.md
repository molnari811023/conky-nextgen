<p align="center">
  <img src="screenshots/banner.png" alt="Conky NextGen">
</p>

# Conky NextGen

Conky NextGen is a modular Conky framework with a Lua/Cairo renderer, Bash
data fetchers, self-contained themed widgets, and a GTK3 visual Designer. It
supports X11 and Wayland-capable Conky builds.

![NextGen desktop](screenshots/desktop.png)

## Engine Requirement: conky-mng

> [!IMPORTANT]
> Conky NextGen requires the **`conky-mng`** engine (Conky 1.25+ compiled with mouse events, Lua 5.4, and flicker-free X11 window reload). Stock distribution builds **do not support mouse events** and will fail.
> - **Supported Distribution — Arch Linux:** Available via [`pkg/PKGBUILD`](pkg/PKGBUILD), AUR (`conky-mng-git`), or the pre-built [`[molnar-repo]`](https://github.com/molnari811023/arch-repo) pacman repository.

> [!NOTE]
> **Arch Linux / Manjaro only (Ubuntu / Debian support removed):** Official Ubuntu/Debian support and `.deb` packaging have been removed — I cannot keep testing across two distributions right now, and I am currently focused on another higher-priority project ([LiTunes](https://github.com/molnari811023/LiTunes)). If you want to run Conky NextGen on Ubuntu/Debian, you are welcome to **fork this repository and adapt it for Ubuntu**.

## Distribution Support: Arch Linux / Manjaro (Ubuntu unmaintained)

Conky NextGen provides dual distribution intelligence that automatically adapts widgets to the host operating system without manual reconfiguration:

| Feature / Metric | Ubuntu / Debian | Arch Linux / Manjaro |
|---|---|---|
| **Package Updates** (`left`, `info`) | APT total updates + Security updates (`conky_updates_apt`, `conky_updates_security`) | Official repository + AUR pending packages (`conky_updates_repo`, `conky_updates_aur`) |
| **Package Count** | `dpkg-query` (`conky_packages_ubuntu`) | `pacman -Q` (`conky_packages_arch`) |
| **Installation Date** | Earliest `dpkg.log` or `/etc/machine-id` | `pacman.log` |
| **Distro Branding** (`tux`) | Ubuntu distributor logo (`images/ubuntu-logo-dark.png`) | Arch Linux logo (`images/archlinux-logo-dark.png`) |
| **Update Dispatcher** (`sh/updates.sh`) | Automatically executes `fetch_updates_ubuntu.sh` | Automatically executes `fetch_updates.sh` |
| **Hardware & GPU** | Native NVML via `conky-mng` + NVIDIA auto-detection in `conky-nextgen start default` | Native NVML / NvCtrl |

## Universal X11 & Wayland Desktop Panel (`panel_systray/`)

A complete, lightweight desktop panel and system tray solution built on Conky NextGen and a single unified C helper binary (`panel_systray`), automatically switching between **X11** and **Wayland** at startup — verified across **Sway, Hyprland, Labwc, Openbox, and i3**:

![Universal X11 and Wayland Panel](screenshots/panel.png)

![Dynamic Start Menu](screenshots/start_menu.png)

- **Start Button & Dynamic Start Menu (`start_menu.conf` / `start_menu.lua`):**
  - Configurable Start button (`START_BTN_CFG`: custom icon or icon-theme name, live right-click toggle between icon-only and icon+label).
  - Dynamically sized popup menu (`X × Y` computed from active XDG categories in `lua/apps.lua`), with hover/click category switching, mouse-wheel scrolling, and automatic close on pointer leave (`MOUSE_LEAVE_ACTION`).
  - Full system-locale support for both XDG categories (via `translate.lua` `.mo` catalogs across 22 languages) and `.desktop` `Name` / `GenericName` modes (cycle live with right-click).
  - Built-in localized **Session / Power bar** (*Lock, Logout, Suspend, Reboot, Shutdown*).
- **Universal Tasklist (`tasklist.lua`):**
  - Uses `wlr-foreign-toplevel-management-unstable-v1` on Wayland and `wmctrl` / `xprop` on X11.
  - Vector SVG app icons resolved through `apps.lua` + `icon_theme.lua` (supports both `hicolor` and `breeze`/`breeze-dark` layouts), left-click activate/minimize toggle, and **middle-click window close**.
- **Pure-Lua Battery Indicator (`battery.lua`):**
  - Reads `/sys/class/power_supply/BAT*` directly via `lfs` (zero external process dependency, auto-hides on desktop PCs) with `breeze-dark` SVG icons, color-coded percentage, and click notification.
- **Panel Clock & Calendar Popup (`clock.lua` / `calendar_popup.conf`):**
  - Centered digital clock; first click opens the interactive calendar/analog-clock popup anchored above the clock, second click closes it (with today highlight and month/year selectors).
- **Wi-Fi Indicator & Popup (`wifi.lua` / `wifi_popup.conf` / `wifi_backend.sh`):**
  - Auto-detects **NetworkManager (`nmcli`)** and **`iwd` (`iwctl`)**; left-click opens a scrollable Wi-Fi popup (power toggle, scan, connect with `kdialog`/`zenity`/`rofi`/GTK3 password prompt, disconnect, right-click forget); right-click on the panel icon triggers a scan.
- **Bluetooth Indicator & Popup (`bluez.lua` / `bt_popup.conf` / `bt_backend.sh`):**
  - Uses **BlueZ (`bluetoothctl`)**; left-click opens a scrollable Bluetooth device list (power toggle, scan, connect/disconnect, right-click remove); right-click on the panel icon toggles Bluetooth power.
- **Audio Volume Indicator (`audio.lua` / `audio_backend.sh`):**
  - Auto-detects **PipeWire (`wpctl`)** and **PulseAudio (`pactl`)**; **mouse-wheel scroll** adjusts volume (+/-5%), left-click toggles mute, right-click opens the mixer (`pavucontrol`/`kmix`).
- **Clipboard History Manager (`clipboard.lua` / `clip_popup.conf` / `clip_backend.sh`):**
  - Works on both **Wayland (`wl-paste`/`wl-copy`)** and **X11 (`xclip`/`xsel`)**; records up to 30 losslessly encoded snippets, supports mouse-wheel scrolling, left-click restore to clipboard, right-click entry delete, and one-click `Clear`.
- **Unified Systray & Native PipeWire Volume (`panel_systray.c`):**
  - **Wayland:** Native `gtk-layer-shell` + `org.kde.StatusNotifierWatcher` + `StatusNotifierHost` (interoperates with external `kded6` watchers) + `libdbusmenu-gtk3` + `librsvg` + built-in PipeWire/PulseAudio volume SNI applet.
  - **X11:** Native XEmbed (`_NET_SYSTEM_TRAY_S<screen>`) tray embedded directly into the Conky panel.
  - Launch & stop scripts: `./panel_systray/start_panel.sh` and `./panel_systray/stop_panel.sh`.

## Experimental: New Drawers, GitHub Widget & Submodule Hot-Reload

> **Status: Experimental / Early Preview** — `lua/draw/sunburst.lua`, `lua/draw/treemap.lua`, `lua/draw/barchart.lua`, and `github.conf` are brand-new modules and are not yet extensively tested across all environments and edge cases.

| GitHub 14-day Traffic (`github.conf`) | Sunburst (`lua/draw/sunburst.lua`) | Treemap (`lua/draw/treemap.lua`) |
|:---:|:---:|:---:|
| ![GitHub Traffic](screenshots/github.png) | ![Sunburst](screenshots/sunburst.png) | ![Treemap](screenshots/treemap.png) |

- **Sunburst Ring Chart (`lua/draw/sunburst.lua` / `sunburst_home.conf`):**
  - Hierarchical radial ring chart inspired by GNOME Baobab, featuring angle-interpolated color wheel, depth darkening, outer `continued` indicator arcs, hover subtips, scroll-wheel depth zoom, multi-level click drill-down, and optional `reset_on_window_leave`.
- **Treemap Chart (`lua/draw/treemap.lua` / `treemap_home.conf`):**
  - Hierarchical rectangular treemap supporting both Baobab's alternating `slice` layout and `squarified` layout, position-based color wheel, auto-fitted leaf labels, floating hover tooltips, scroll-wheel depth zoom, and multi-level drill-down.
- **Resizable Autoscale Bar Chart (`lua/draw/barchart.lua`):**
  - Generic, resizable vertical & clustered bar chart (`autoscale = true` scales the peak value to 100%) with inside/top/below value labels, auto-fitting X labels, rounded tops, and hover tooltips — ready for any data series.
- **GitHub Traffic & Stats Widget (`github.conf` / `sh/github.sh` / `lua/github/`):**
  - Uses `gh` CLI to fetch stars, forks, 14-day clones/views (with zero-filled days), and top referrers for one or more repositories configured in `~/.config/conky-nextgen/github.conf`. Click the repository title to cycle through tracked repos.
- **Submodule `SIGUSR1` Hot-Reload (`lua/core/hot_reload.lua`):**
  - Automatically watches all project-local Lua modules loaded via `require()` (`package.searchpath` + `lfs` `mtime`) and triggers a live `SIGUSR1` reload on the Conky process whenever any `lua/core/*`, `lua/draw/*`, or `lua/github/*` file is edited (disable with `_HOT_RELOAD = false`).
- **Generic & Designer-Ready:**
  - `sunburst`, `treemap`, and `barchart` accept any Lua table or `data()` callback with no hardcoded shell scripts, and are exposed as configurable widget types in `nextgen-designer`.

## Design Inspirations & Architecture

Conky NextGen combines ideas from several standalone Linux desktop tools into a single modular Lua/Cairo framework — without pulling them in as runtime dependencies:

* **Awesome WM & Ironbar** — Inspired the X11/Wayland desktop panel (`panel_systray`), tasklist, system tray bridge, and the XDG-compliant Start menu (`apps.lua`, respecting local `~/.local/share/applications` overrides).
* **GNOME DING (Desktop Icons NG)** — Desktop-pinning behavior so widgets behave like native desktop elements across X11 and Wayland compositors.
* **KDE Plasma (`kdeglobals` / Breeze)** — Live desktop color-scheme synchronization (`lua/core/plasma.lua`) and adaptive SVG icon theming.
* **Kodi Open-Meteo Addon** — Multi-source weather, astronomy, air-quality, and radar-tile data pipeline, plus the lightweight Lua `get_tr` translation helper (replacing runtime gettext bindings).
* **Neovim** — Strict Lua module separation (`lua/core/`, `lua/draw/`, `lua/hardware/`, `lua/iphone/`, `lua/tether/`, etc.) with thin facade entrypoints.
* **GNOME Baobab & KDE Filelight** — Hierarchical `sunburst` and `treemap` Cairo drawers *(Experimental)* paired with safe filesystem traversal that skips unreadable paths and virtual filesystems.
* **[sptlrx](https://github.com/raitonoberu/sptlrx)** — Served as the foundation and inspiration for the synchronized live lyrics module (`lyrics.conf`, `lua/lyrics.lua`, `lua/lyrics_daemon.lua`, `lua/draw/lyrics.lua`), tracking active MPRIS playback and displaying time-synced lyrics directly on the desktop.

### Optional Ecosystem & Telemetry Backends

When enabled, specialized fetchers integrate with external CLI/API tools cleanly via cached JSON/IPC:

* **`gogcli` (`fetch_google.sh` / `gog_open_mail.sh`)** — Google Workspace / Gmail / Calendar integration.
* **`pyicloud` & `libimobiledevice` / `usbmuxd`** — Apple iCloud, Find My iOS GPS, iCloud storage, and wired USB iPhone telemetry (`ipheth`, battery, negotiated USB speed).
* **`tetherd` (`tetherd.sock` / `lua/tether/`)** — Wireless Apple Continuity daemon for live AirPods battery levels, cellular signal bars, unread iMessage/SMS counts, and active call status.
* **`googlefindmytools`** — Google Find My Device (Android) E2EE location telemetry *(WIP)*.
* **`cava`, `playerctl` & `vnstat`** — Real-time audio spectrum visualizer, MPRIS media/lyrics sync, and historical network traffic stats.

## Mobile & Ecosystem Integration: Apple iOS & Google Android

Conky NextGen extends system monitoring beyond desktop hardware, integrating mobile telemetry directly into your desktop environment.

### Apple iOS & iCloud Suite
> **Status:** Backend telemetry & data engine 100% complete and verified; Cairo/Lua widget UI in final polish (`apple.conf` / `apple.lua`).

- **Live Find My GPS & Dynamic Maps:** Real-time device positioning via secure iCloud session with automated reverse geocoding (street, city, postal code) and dynamic OpenStreetMap 512×512 tile rendering (`tmp/iphone_map.png`) featuring a glowing radar beacon.
- **Persistent Auth & Security:** Automated SRP6a and Apple 2FA token caching (`~/.local/share/pyicloud/`) requiring zero recurring browser logins.
- **iCloud Storage Analytics:** Real-time quota breakdown (Total, Used, Free, percentage) and category-level storage visualization (Backups, Photos, Documents, Messages, Mail).
- **Dual-Path Hardware Telemetry:**
  - **Wired (USB 3.2 Gen 2 / USB 2.0):** Hardware speed negotiation, battery level, charging state, and kernel `ipheth` tethering detection via `usbmuxd` / `libimobiledevice`.
  - **Wireless Continuity:** Apple Continuity daemon integration (`tetherd.sock`) tracking AirPods battery levels, cellular signal strength bars, unread iMessage/SMS count, and active call status.
- **Music, Apple Books & Audiobooks (`rustunes_patched`):** Reads iOS Music library stats (`rustunes library stats`) and Apple Books / Audiobooks inventory (`rustunes books list` / `list-audiobooks`). Note: the `books` subcommands require our patched build (`pkg/rustunes_patched/` / `rustunes_patched` in `molnar-repo`) until upstream [fbiba/rustunes#6](https://github.com/fbiba/rustunes/pull/6) is merged.
- **Lua Engine & Performance:** High-speed data bindings (`lua/hardware/iphone.lua`, `lua/hardware/tether.lua`, `lua/icloud/data.lua`) benchmarked at under 0.15 ms execution time with conditional rendering hooks (`draw_me`).

### Google Find My Device (Android Suite)
> **Status:** Architecture and backend telemetry logic currently being written.

- **Spot & Nova E2EE API:** Integration with `googlefindmytools-git` for querying Google's end-to-end encrypted device location network.
- **Android Device Tracking:** Planned live positioning, battery telemetry, and device status cards.
- **Unified Visuals:** Will share the same declarative LEGO card system, dynamic map tiles, and KDE Plasma auto-color harmonization as the Apple suite.

## Quick start

### Method 1: Git Clone (Recommended / Stable)

Cloning the repository directly is the most mature and battle-tested way to run Conky NextGen:

```bash
git clone https://github.com/molnari811023/conky-nextgen.git ~/.conky
cd ~/.conky

# Fetch weather, alerts, maps, media, network, and optional Google data.
bash sh/fetch_all.sh

# Start any widget directly (dynamic paths allow launching from any directory).
conky -c clock_cal.conf
# Or any custom/renamed configuration:
conky -c akarmi.conf

# Start the visual Designer.
python3 sh/designer/main.py
```

The default weather location is Vienna. Supply a city name to fetch weather
for another location:

```bash
bash sh/fetch_all.sh Budapest
```

### Method 2: Arch Linux Package (`conky-nextgen` — PKGBUILD)

> [!NOTE]
> **Package status notice:**
> - **Arch Linux** is the only actively maintained and tested target. Use [`pkg/PKGBUILD`](pkg/PKGBUILD) / `pkg/build_nextgen_arch.sh` or **Method 3 (`[molnar-repo]`)** below.
> - **Debian / Ubuntu:** Unsupported — `.deb` build scripts have been removed. If you need Ubuntu/Debian support, feel free to fork this repository and adapt it for your distribution.
> - **Fallback:** Cloning the repository directly (**Method 1**) and launching widgets via `conky -c <widget>.conf` works out of the box.

### Method 3: Arch Linux `pacman` Repository (`[molnar-repo]`)

Pre-built Arch Linux packages (`conky-nextgen-git`, `conky-mng`, `python-pyicloud`, `googlefindmytools-git`) are hosted in [`molnari811023/arch-repo`](https://github.com/molnari811023/arch-repo).

Add the following to `/etc/pacman.conf`:

```ini
[molnar-repo]
SigLevel = Optional TrustAll
Server = https://molnari811023.github.io/arch-repo/$arch
```

Then sync and install:

```bash
sudo pacman -Sy
sudo pacman -S conky-nextgen-git conky-mng python-pyicloud googlefindmytools-git
```

Once installed, it provides:
- CLI widget manager: `conky-nextgen start [widget]`, `conky-nextgen stop`, `conky-nextgen list`, `conky-nextgen status`
- Shell auto-completion: native Bash completion with Tab support for commands and widget names
- Visual Designer application launcher: `nextgen-designer`
- UNIX manual pages: `man conky-nextgen` and `man nextgen-designer`

### Customizing Widgets & Fixing "Show Desktop" (Win + D)

> [!TIP]
> **Conky Configuration Reference:**
> For the complete reference of all Conky window and layout settings, run **`man conky`**.
>
> In Conky 1.25+ (`conky-mng`), legacy options `own_window_argb_visual` (removed) and `own_window_transparent` (deprecated) are no longer needed. ARGB support is always enabled automatically, and background transparency is controlled directly with `own_window_color` using an alpha channel (e.g. `'#0000'` for fully transparent background, or `'#8000'` for semi-transparent).

System widgets installed under `/usr/share/conky-nextgen/` are read-only templates. To customize widget positions or window behavior:

1. **Copy the widget to your home directory:**
   ```bash
   # Copy all templates to ~/.conky:
   conky-nextgen init ~/.conky

   # Or copy an individual widget:
   cp /usr/share/conky-nextgen/clock_cal.conf ~/.conky/akarmi.conf
   ```

2. **Prevent disappearing on "Show Desktop" (`Win + D` / `Super + D`):**
   In desktop environments like MATE, XFCE, or GNOME, pressing `Win+D` may minimize Conky if `own_window_type` is not tailored to your compositor.
   
   Edit your `~/.conky/akarmi.conf` file:
   ```lua
   conky.config = {
       -- Output backend (Conky 1.25+):
       output_backend = 'x11',

       -- Window behavior settings (see man conky for all options):
       own_window = true,
       own_window_color = '#0000',  -- fully transparent background in Conky 1.25+
       own_window_class = 'Conky',

       -- Option A: 'normal' with below/sticky hints (best for mouse clicks in MATE / XFCE)
       own_window_type = 'normal',
       own_window_hints = 'undecorated,below,sticky,skip_taskbar,skip_pager',

       -- Option B: 'desktop' (pinned to root desktop, immune to Win+D in most DEs)
       -- own_window_type = 'desktop',

       -- Option C: 'dock' (treated as a system panel, stays below/above windows)
       -- own_window_type = 'dock',

       -- Screen coordinates:
       alignment = 'top_right',
       gap_x = 20,
       gap_y = 50,
   }
   ```

3. **Launch your customized widget:**
   ```bash
   conky -c ~/.conky/akarmi.conf
   # Or using the CLI:
   conky-nextgen start akarmi
   ```

The Designer writes widget files atomically and sends `SIGUSR1` to reload the
live preview without restarting the Conky process.

## Included widgets

Every root-level `.conf` file starts the matching `.lua` widget. The complete suite of 20 widgets includes:

| Widget | Purpose | Distribution Support |
|---|---|---|
| `clock_cal`, `clock_cal_combi` | analog clock and interactive multi-view calendar | Universal |
| `cpu`, `mem_swap` | CPU usage, per-core metrics, RAM and Swap usage | Universal |
| `disk`, `disk_2_bars` | storage usage, I/O rates, and NVMe temperatures | Universal |
| `nvidia` | NVIDIA GPU temperature, VRAM usage, and NVML metrics | Universal (NVML) |
| `info`, `left` | system dashboard, kernel, uptime, session, and package updates | Ubuntu (APT / Security) & Arch (Repo / AUR) |
| `top` | interactive process monitor (top CPU vs top memory consumers) | Universal |
| `network`, `wifi`, `vnstat` | network interface traffic, ping latency, session & monthly stats | Universal |
| `weather` | multi-view weather (current conditions, hourly, 7-day forecast, air quality) | Universal |
| `now-playing`, `lyrics` | media player tracker with synchronized live lyrics (Audacious, MPRIS) | Universal |
| `tux` | Tux mascot with dynamic distribution branding | Ubuntu & Arch / Manjaro |
| `visualizer` | audio visualizer (CAVA integration) | Universal |
| `google` | interactive web/search bookmarks panel | Universal |
| `widget` | Designer-managed general-purpose widget | Universal |

## Screenshots

| Clock and calendar | Calendar view | System information |
|:---:|:---:|:---:|
| ![Clock and calendar](screenshots/clock_cal.png) | ![Calendar](screenshots/clock_cal_calendar.png) | ![System information](screenshots/info.png) |

| CPU | CPU alternative view | Memory and swap |
|:---:|:---:|:---:|
| ![CPU](screenshots/cpu_main.png) | ![CPU alternative view](screenshots/cpu_view_1.png) | ![Memory and swap](screenshots/mem_swap.png) |

| Disk | NVIDIA GPU | Top processes | Top processes alternative view |
|:---:|:---:|:---:|:---:|
| ![Disk](screenshots/disk.png) | ![NVIDIA GPU](screenshots/nvidia.png) | ![Top processes](screenshots/top.png) | ![Top processes alternative view](screenshots/top_view_1.png) |

| Current weather | Hourly forecast | Daily forecast |
|:---:|:---:|:---:|
| ![Current weather](screenshots/weather.png) | ![Hourly forecast](screenshots/weather_view_1.png) | ![Daily forecast](screenshots/weather_view_2.png) |

| Sunburst (`lua/draw/sunburst.lua`) | Treemap (`lua/draw/treemap.lua`) | GitHub 14-day Traffic (`lua/draw/barchart.lua`) |
|:---:|:---:|:---:|
| ![Sunburst](screenshots/sunburst.png) | ![Treemap](screenshots/treemap.png) | ![GitHub Traffic](screenshots/github.png) |

![Designer](screenshots/designer.png)

## Engine Highlights: Plasma Theme, Interactive Groups & Jobs

- **KDE Plasma Live Theme Sync (`lua/core/plasma.lua`):**
  - Set `_PLASMA_THEME = true` (or `DEFAULT_THEME = "plasma"`) to follow your live `~/.config/kdeglobals` color scheme automatically.
  - Uses pure Lua + LuaFileSystem (`lfs.attributes(path, "modification")`) `mtime` tracking so the file is only re-parsed when modified, exposing `PLASMA`, `PLASMA_HEX`, and `THEMES.plasma`.
- **Interactive Groups (`drag`, `expand` & `scroll`):**
  - `_GROUPS` entries support `draggable = true` (drag cards vertically to reorder live), `collapsed = true`, and `collapsed_height` (with `header = true` items kept visible and automatic reflow).
  - `lua/core/mouse.lua` supports `expand`, `drag` (`"group"` / `"group_free"` / custom callback with `dx`/`dy`), and item-level `scroll` / `scroll_up` / `scroll_down`.
- **Background Jobs Scheduler (`~/.config/conky-nextgen/jobs.conf` & `sh/jobs.sh`):**
  - Toggle individual background fetchers (`weather`, `alerts`, `map`, `network`, `nowplaying`, `updates`, `vnstat`, `google`, `icloud`, `antigravity`) and intervals via `conky-nextgen jobs` (`status`, `enable`, `disable`, `set`, `install-timer`, `install-cron`) or the Designer **Jobs** tab.

## Designer

Run the GTK3 Designer with:

```bash
python3 sh/designer/main.py
```

It edits `widget.lua` and `widget.conf`, provides a live Conky preview, and
includes widget, theme (including the **Use KDE Plasma Theme** toggle), view,
group (`draggable`, `collapsed`, `collapsed_height`), mouse, weather, **Jobs**
(`jobs.conf` + `systemd --user` timer / `crontab`), and Conky configuration
controls. Module profiles are fixed checkboxes in the left-side **Profile**
panel, so selecting them does not cover any other control.

Profiles choose data modules while every visual renderer remains available:

| Profile | Loads data for |
|---|---|
| `basic` | no additional data source |
| `weather` | weather, alerts, air quality, sun, moon, city, and icons |
| `system` | hardware, battery, DMI, MTP, network, sensors, and USB |
| `media` | now-playing and song-text data |
| `panel` | panel system data |
| `google` | Google cache data |
| `apple` | complete Apple suite (iPhone hardware, battery, tethering, AirPods, and iCloud Find My / quota) |
| `icloud` | Apple iCloud data (Find My GPS, map tile, storage quota) |
| `full` | weather, system, media, Google, and Apple suite data |

Profiles can be combined, for example:

```lua
MODULE_PROFILE = { "weather", "media" }
```

`full` is exclusive. Invalid profile definitions, missing required modules,
and invalid Lua renderer expressions fail explicitly instead of being silently
ignored.

## Fetching data

All fetchers are Bash scripts. Run them with `bash`, not a generic `sh`
wrapper. They update the generated `tmp/` cache, which is intentionally not
stored in Git.

| Command | Purpose |
|---|---|
| `bash sh/fetch_all.sh` | fetch all regular data |
| `bash sh/fetch_all.sh weather` | fetch weather only |
| `bash sh/fetch_all.sh alerts` | fetch MeteoAlarm alerts |
| `bash sh/fetch_all.sh map` | fetch weather maps |
| `bash sh/fetch_all.sh nowplaying` | fetch media-player data (Audacious, MPRIS) |
| `bash sh/fetch_all.sh network` | fetch ping and public-IP data |
| `bash sh/fetch_all.sh google` | fetch optional Google data through `gog` |
| `bash sh/updates.sh` | universal update dispatcher (APT on Ubuntu, pacman/AUR on Arch) |
| `bash sh/fetch_updates_ubuntu.sh` | fetch Ubuntu APT and Security update counts |
| `bash sh/fetch_updates.sh` | fetch Arch Linux repo and AUR update counts |
| `bash sh/fetch_icloud.sh` | fetch Apple iCloud & Find My iOS telemetry (GPS, map tile, quota, battery) |
| `lua lua/lyrics_daemon.lua` | standalone synchronized lyrics synchronizer (Audacious / LRCLIB) |

For periodic refreshes, use Bash explicitly in cron:

```cron
0 * * * * /bin/bash /path/to/conky-nextgen/sh/fetch_all.sh && /bin/bash /path/to/conky-nextgen/sh/updates.sh
```

## Requirements

Package names vary between distributions. The project needs:

- Conky built with Lua, Cairo, Xft, Imlib2, and RSVG support;
- Python 3 with PyGObject/GTK3 for the Designer;
- Bash, `curl`, `jq`, and `python3` for the fetcher framework;
- Lua bindings including `cairo`, `rsvg`, `imlib2`, `lfs`, and `dkjson`;
- `ImageMagick` for map images and `ping` for network latency;
- optional tools according to enabled modules: `playerctl`, `cmus-remote`,
  `mpc`, `mocp`, `gog`, `lm-sensors`, `upower`, and Arch package tools.

## Project layout

```text
.
├── *.lua / *.conf   standalone widget bundles
├── debug/           renderer stress tests and diagnostics
├── icons/           weather, moon, wind, and UI assets
├── language/        gettext catalogs and translation template
├── lua/             core engine, renderers, and data modules
├── panel_systray/   panel and systray helper sources/configuration
├── pkg/             package build files and patches
├── sh/              fetchers and the GTK3 Designer
├── tools/           development utilities
└── tmp/             generated runtime cache
```

## Documentation and validation

The detailed, source-derived reference is in
[NextGen.md](NextGen.md). It documents the renderer properties, Lua modules,
fetchers, Designer components, profiles, translations, panel integration, and
debug tooling.

Run the Designer schema and round-trip regression test with:

```bash
cd sh/designer
python3 tests/test_widget_schema.py
```
