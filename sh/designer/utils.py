#{{{
#  Conky NextGen Framework
#  Author: István Molnár
#  GitHub: https://github.com/molnari811023/conky-nextgen
#  Description: Modular Conky UI framework (Lua engine + Bash backend)
#}}}
#{{{
# ## utils.py
#
# Shared helpers for the designer: resolves the conky-nextgen root
# (--conky-dir flag, CONKY_NEXTGEN_DIR env var, ~/.config
# /conky-designer.conf, or the in-tree layout), persists/restores the
# main window state (maximized flag + size) in a JSON file, clamps a
# window size to the monitor workarea, and offers small widgets
# helpers: list summary hints, Lua string escaping and a height
# heuristic for stacking newly added widget items.
#
# **Exposed/global:**
# - `_find_conky_dir()` — resolve the conky-nextgen root directory
# - `_load_window_state()` — read saved window state JSON
# - `_save_window_state(win)` — write window state (maximized/size)
# - `_clamp_size(w, h)` — clamp a size to the current monitor workarea
# - `_item_summary(item, max_len=28)` — short hint text for the items list
# - `_lua_escape(s)` — escape a string into a Lua double-quoted literal
# - `_infer_item_height(item)` — estimated height for stacking new widgets
# - `CONKY_DIR`, `HERE`, `STATE_FILE`, `WIDGET_LUA`, `MAIN_LUA`,
#   `ICON_PATH`, `THEME_NAME`, `WORK_DIR`, `LIVE_CLEAR_LUA`, `HELP_DIR`,
#   `CONKY_MAN_GZ`, `CONKY_MANUAL_HTML`, `NEXTGEN_MD`,
#   `NEXTGEN_HANDBOOK_HTML` — resolved paths and constant globals
#
# **Usage / dependencies:**
# - PyGObject `Gdk` (window state + workarea), stdlib `sys`, `os`,
#   `re`, `json`, `tempfile`
#}}}
"""Path resolution, window state, and small utility functions."""
import sys
import os
import re
import json
import tempfile

import gi
gi.require_version("Gdk", "3.0")
from gi.repository import Gdk


def _find_conky_dir():
    """Resolve the conky-nextgen root directory.

    Priority:
      1. --conky-dir <path> CLI flag
      2. CONKY_NEXTGEN_DIR environment variable
      3. conky_dir = <path> in ~/.config/conky-designer.conf
      4. default: in-tree layout (this file is sh/designer/main.py)
    """
    if "--conky-dir" in sys.argv:
        i = sys.argv.index("--conky-dir")
        if i + 1 < len(sys.argv):
            return os.path.abspath(sys.argv[i + 1])

    env = os.environ.get("CONKY_NEXTGEN_DIR")
    if env:
        return os.path.abspath(env)

    cfg = os.path.expanduser("~/.config/conky-designer.conf")
    if os.path.exists(cfg):
        try:
            with open(cfg) as f:
                for line in f:
                    m = re.match(r"\s*conky_dir\s*=\s*[\"']?([^\"'\s]+)", line)
                    if m:
                        return os.path.abspath(m.group(1))
        except OSError:
            pass

    tree_dir = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
    if not os.access(tree_dir, os.W_OK) or tree_dir.startswith("/usr"):
        user_conky = os.path.expanduser("~/.conky")
        os.makedirs(user_conky, exist_ok=True)
        return user_conky
    return tree_dir


HERE = os.path.dirname(os.path.abspath(__file__))

STATE_FILE = os.path.expanduser("~/.config/conky-designer-state.json")


def _load_window_state():
    try:
        with open(STATE_FILE) as f:
            return json.load(f)
    except (OSError, ValueError):
        return {}


def _save_window_state(win):
    state = _load_window_state()
    win_win = win.get_window()
    maximized = bool(
        win_win is not None
        and (win_win.get_state() & Gdk.WindowState.MAXIMIZED)
    )
    state["maximized"] = maximized
    if not maximized:
        w, h = win.get_size()
        state["width"] = w
        state["height"] = h
    try:
        with open(STATE_FILE, "w") as f:
            json.dump(state, f)
    except OSError:
        pass


CONKY_DIR = _find_conky_dir()
WIDGET_LUA = os.path.join(CONKY_DIR, "widget.lua")
MAIN_LUA = os.path.join(CONKY_DIR, "main.lua")
ICON_PATH = next(
    (p for p in (
        os.path.join(CONKY_DIR, "nd.svg"),
        "/usr/share/conky-nextgen/nd.svg",
        os.path.join(HERE, "icons", "conky_128.png"),
    ) if os.path.exists(p)),
    None,
)

THEME_NAME = "theme"

WORK_DIR = tempfile.mkdtemp(prefix="conky_designer_")

LIVE_CLEAR_LUA = os.path.join(HERE, "live_clear.lua")

HELP_DIR = os.path.join(tempfile.gettempdir(), "conky-designer-help")
CONKY_MAN_GZ = "/usr/share/man/man1/conky.1.gz"
CONKY_MANUAL_HTML = os.path.join(HELP_DIR, "conky-manual.html")
NEXTGEN_MD = next(
    (p for p in (
        os.path.join(CONKY_DIR, "NextGen.md"),
        "/usr/share/conky-nextgen/NextGen.md",
    ) if os.path.exists(p)),
    os.path.join(CONKY_DIR, "NextGen.md"),
)
NEXTGEN_HANDBOOK_HTML = os.path.join(HELP_DIR, "nextgen-handbook.html")


def _clamp_size(w, h):
    """Clamp a window size to the workarea of the monitor under the cursor."""
    try:
        disp = Gdk.Display.get_default()
        if disp is None:
            return w, h
        try:
            ptr = disp.get_pointer()
            x, y = ptr[1], ptr[2]
            mon = disp.get_monitor_at_point(x, y)
        except Exception:
            mon = disp.get_primary_monitor()
        if mon is None:
            return w, h
        wa = mon.get_workarea()
        w = min(int(w), max(int(wa.width), 320))
        h = min(int(h), max(int(wa.height), 240))
    except Exception:
        pass
    return w, h


def _item_summary(item, max_len=28):
    """Short human-readable hint for the items list."""
    t = item.get("type", "")
    if t == "text":
        raw = str(item.get("text", ""))
    elif t in ("bar", "ring", "graph"):
        raw = str(item.get("value", ""))
    elif t in ("image", "svg"):
        raw = os.path.basename(str(item.get("path", "")))
    elif t == "background":
        w = item.get("w", 0) or 0
        h = item.get("h", 0) or 0
        raw = f"{w}x{h}" if w and h else "full"
    elif t == "line":
        raw = f"{item.get('x1', 0)},{item.get('y1', 0)} → {item.get('x2', 0)},{item.get('y2', 0)}"
    else:
        raw = ""
    raw = raw.strip().replace("\n", " ")
    return raw if len(raw) <= max_len else raw[: max_len - 1] + "…"


def _lua_escape(s):
    """Escape a string for safe inclusion in a Lua double-quoted literal."""
    return s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n")


def _infer_item_height(item):
    """Rough height heuristic for stacking newly added widgets."""
    t = item.get("type", "")
    h = item.get("h")
    if isinstance(h, (int, float)) and h > 0:
        return h
    if t == "text":
        try:
            return int(item.get("size") or 12) * 2 + 4
        except (TypeError, ValueError):
            return 40
    if t == "clock":
        try:
            return int(item.get("radius") or 60) + 10
        except (TypeError, ValueError):
            return 70
    if t == "ring":
        try:
            return int(item.get("radius") or 50) + 10
        except (TypeError, ValueError):
            return 60
    if t == "bar":
        try:
            return int(item.get("height") or 12) + 6
        except (TypeError, ValueError):
            return 18
    if t == "graph":
        try:
            return int(item.get("height") or 40) + 6
        except (TypeError, ValueError):
            return 46
    if t == "calendar":
        try:
            return int(item.get("row_h") or 20) * 9 + 30
        except (TypeError, ValueError):
            return 210
    if t == "sunburst":
        try:
            ir = int(item.get("inner_radius") or 48)
            md = int(item.get("max_depth") or 4)
            rw = int(item.get("ring_width") or 28)
            rg = int(item.get("ring_gap") or 2)
            return (ir + md * (rw + rg)) * 2
        except (TypeError, ValueError):
            return 240
    if t == "treemap":
        try:
            return int(item.get("h") or item.get("height") or 300)
        except (TypeError, ValueError):
            return 300
    if t == "barchart":
        try:
            return int(item.get("h") or item.get("height") or 160)
        except (TypeError, ValueError):
            return 160
    if t == "line":
        return 10
    if t == "background":
        return 0
    return 40
