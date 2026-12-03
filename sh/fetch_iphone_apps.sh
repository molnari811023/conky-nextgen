#!/bin/bash
#{{{
#  Conky NextGen Framework
#  Author: István Molnár
#  GitHub: https://github.com/molnari811023/conky-nextgen
#  Description: Modular Conky UI framework (Lua engine + Bash backend)
#}}}
#{{{
# ## fetch_iphone_apps — non-blocking iPhone App Documents storage & icon fetcher
#
# Discovers the connected iPhone's GVFS AFC Documents mount (`afc:host=<udid>,port=3`),
# auto-mounts it via `gio mount` if needed, measures each app folder's byte size
# with `du -sb`, resolves display names and cached 204x204 PNG icons via Gio,
# and atomically writes `$TMP_DIR/iphone_apps.json`.
#}}}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]] && [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
	cat <<'EOF'
Usage: fetch_iphone_apps.sh [UDID]

Measure connected iPhone App Documents sizes (excluding .Trash), DCIM folder,
Music library stats (via rustunes), and fetch 204x204 iOS app icons into
$TMP_DIR/iphone_apps.json.

Arguments:
  UDID          Optional iPhone UDID (auto-detected via GVFS or idevice_id)

Options:
  -h, --help    Show this help message and exit
EOF
	exit 0
fi

_SELF_DIR="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
source "$_SELF_DIR/common.sh"

LOCK_FILE="$TMP_DIR/iphone_apps_fetch.lock"
OUT_FILE="$TMP_DIR/iphone_apps.json"
TMP_OUT="$TMP_DIR/iphone_apps.json.tmp"

exec 9>"$LOCK_FILE"
if ! flock -n 9; then
	exit 0
fi

UDID="${1:-}"
UID_NUM="$(id -u)"
GVFS_DIR="/run/user/$UID_NUM/gvfs"

# Auto-detect UDID from GVFS or idevice_id if not passed
if [ -z "$UDID" ] && [ -d "$GVFS_DIR" ]; then
	for d in "$GVFS_DIR"/afc:host=*,port=3; do
		[ -d "$d" ] || continue
		base="$(basename "$d")"
		UDID="${base#afc:host=}"
		UDID="${UDID%,port=3}"
		break
	done
fi

if [ -z "$UDID" ] && command -v idevice_id >/dev/null 2>&1; then
	UDID="$(timeout 2 idevice_id -l 2>/dev/null | head -n 1 | tr -d '[:space:]')"
fi

if [ -z "$UDID" ]; then
	exit 0
fi

MOUNT_DIR="$GVFS_DIR/afc:host=${UDID},port=3"
ROOT_MOUNT_DIR="$GVFS_DIR/afc:host=${UDID}"
if [ ! -d "$MOUNT_DIR" ] && command -v gio >/dev/null 2>&1; then
	timeout 8 gio mount "afc://${UDID}:3/" >/dev/null 2>&1 || true
fi
if [ ! -d "$ROOT_MOUNT_DIR" ] && command -v gio >/dev/null 2>&1; then
	timeout 8 gio mount "afc://${UDID}/" >/dev/null 2>&1 || true
fi

if [ ! -d "$MOUNT_DIR" ] && [ ! -d "$ROOT_MOUNT_DIR/DCIM" ]; then
	exit 0
fi

python3 - "$UDID" "$MOUNT_DIR" "$ROOT_MOUNT_DIR" "$TMP_OUT" <<'PYEOF'
import concurrent.futures
import json
import os
import shutil
import subprocess
import sys
import time

udid, mount_dir, root_mount_dir, tmp_out = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4]

entries = []
if os.path.isdir(mount_dir):
    try:
        entries = sorted(
            e for e in os.listdir(mount_dir)
            if not e.startswith(".") and os.path.isdir(os.path.join(mount_dir, e))
        )
    except OSError:
        entries = []

dcim_dir = os.path.join(root_mount_dir, "DCIM")
has_dcim = os.path.isdir(dcim_dir)

if not entries and not has_dcim:
    payload = {
        "udid": udid,
        "mount_path": mount_dir,
        "updated": int(time.time()),
        "total_bytes": 0,
        "total_trash_bytes": 0,
        "dcim": None,
        "apps": [],
    }
    with open(tmp_out, "w", encoding="utf-8") as f:
        json.dump(payload, f, ensure_ascii=False, indent=2)
    sys.exit(0)

paths = [os.path.join(mount_dir, e) for e in entries]
if has_dcim:
    paths.append(dcim_dir)
sizes = {}

def measure_dir(p):
    active_b = 0
    trash_b = 0
    try:
        proc = subprocess.run(
            ["timeout", "20", "du", "-sb", "--exclude=.Trash", "--exclude=.Trashes", "--", p],
            capture_output=True,
            text=True,
            check=False,
        )
        line = proc.stdout.strip().splitlines()[0] if proc.stdout.strip() else ""
        parts = line.split("\t", 1)
        if len(parts) == 2 and parts[0].isdigit():
            active_b = int(parts[0])
    except Exception:
        pass
    for tname in (".Trash", ".Trashes"):
        tp = os.path.join(p, tname)
        if os.path.isdir(tp):
            try:
                proc = subprocess.run(
                    ["timeout", "20", "du", "-sb", "--", tp],
                    capture_output=True,
                    text=True,
                    check=False,
                )
                line = proc.stdout.strip().splitlines()[0] if proc.stdout.strip() else ""
                parts = line.split("\t", 1)
                if len(parts) == 2 and parts[0].isdigit():
                    trash_b += int(parts[0])
            except Exception:
                pass
    return p, active_b, trash_b

with concurrent.futures.ThreadPoolExecutor(max_workers=min(16, len(paths))) as ex:
    for p, active_b, trash_b in ex.map(measure_dir, paths):
        sizes[p] = (active_b, trash_b)

gio_mod = None
try:
    import gi
    gi.require_version("Gio", "2.0")
    from gi.repository import Gio
    gio_mod = Gio
except Exception:
    gio_mod = None

cache_icon_dir = os.path.expanduser("~/.cache/libimobiledevice/icons")
os.makedirs(cache_icon_dir, exist_ok=True)

def ensure_system_icons(bundle_ids):
    missing = [b for b in bundle_ids if not os.path.isfile(os.path.join(cache_icon_dir, f"{b}.png"))]
    if not missing:
        return
    try:
        import ctypes
        lib = ctypes.CDLL("libimobiledevice-1.0.so")
        dev = ctypes.c_void_p()
        if lib.idevice_new(ctypes.byref(dev), udid.encode()) != 0:
            return
        client = ctypes.c_void_p()
        if lib.sbservices_client_start_service(dev, ctypes.byref(client), b"conky-nextgen") == 0:
            for b in missing:
                pngdata = ctypes.POINTER(ctypes.c_char)()
                pngsize = ctypes.c_uint64()
                if lib.sbservices_get_icon_pngdata(client, b.encode(), ctypes.byref(pngdata), ctypes.byref(pngsize)) == 0 and pngsize.value > 0:
                    with open(os.path.join(cache_icon_dir, f"{b}.png"), "wb") as f:
                        f.write(ctypes.string_at(pngdata, pngsize.value))
            lib.sbservices_client_free(client)
        lib.idevice_free(dev)
    except Exception:
        pass

ensure_system_icons(["com.apple.Music", "com.apple.camera", "com.apple.iBooks"])

def fmt_bytes(b):
    if b >= 1073741824:
        return round(b / 1073741824, 2), "GiB"
    if b >= 1048576:
        return round(b / 1048576, 1), "MiB"
    if b >= 1024:
        return round(b / 1024, 1), "KiB"
    return int(b), "B"

apps = []
total_bytes = 0
total_trash_bytes = 0

for bundle_id in entries:
    full_path = os.path.join(mount_dir, bundle_id)
    b, tb = sizes.get(full_path, (0, 0))
    total_bytes += b
    total_trash_bytes += tb
    display_name = bundle_id
    icon_path = ""

    if gio_mod is not None:
        try:
            gf = gio_mod.File.new_for_path(full_path)
            info = gf.query_info("standard::display-name,standard::icon", gio_mod.FileQueryInfoFlags.NONE, None)
            dn = info.get_display_name()
            if dn:
                display_name = dn
            ic = info.get_icon()
            if isinstance(ic, gio_mod.FileIcon):
                icf = ic.get_file()
                if icf:
                    p = icf.get_path() or ""
                    if p and os.path.isfile(p):
                        icon_path = p
        except Exception:
            pass

    if not icon_path:
        fallback_png = os.path.join(cache_icon_dir, f"{bundle_id}.png")
        if os.path.isfile(fallback_png):
            icon_path = fallback_png

    val, unit = fmt_bytes(b)
    tval, tunit = fmt_bytes(tb)
    apps.append({
        "bundle_id": bundle_id,
        "name": display_name,
        "path": full_path,
        "icon": icon_path,
        "bytes": b,
        "size": val,
        "unit": unit,
        "trash_bytes": tb,
        "trash_size": tval,
        "trash_unit": tunit,
    })

apps.sort(key=lambda a: (-(a["bytes"] + a["trash_bytes"]), a["name"].lower()))

dcim_obj = None
if has_dcim:
    db, dtb = sizes.get(dcim_dir, (0, 0))
    dval, dunit = fmt_bytes(db)
    photos_icon = os.path.join(cache_icon_dir, "com.apple.camera.png")
    dcim_obj = {
        "name": "DCIM",
        "path": dcim_dir,
        "icon": photos_icon if os.path.isfile(photos_icon) else "",
        "bytes": db,
        "size": dval,
        "unit": dunit,
        "trash_bytes": dtb,
    }

music_obj = None
rustunes_bin = shutil.which("rustunes")
if not rustunes_bin:
    for cand in ("~/.local/bin/rustunes", "~/.cargo/bin/rustunes"):
        p = os.path.expanduser(cand)
        if os.path.isfile(p) and os.access(p, os.X_OK):
            rustunes_bin = p
            break
if rustunes_bin:
    try:
        rproc = subprocess.run(
            ["timeout", "5", rustunes_bin, "--device", udid, "library", "stats", "--message-format", "json"],
            capture_output=True,
            text=True,
            check=False,
        )
        for line in rproc.stdout.splitlines():
            if '"kind":"library_stats"' in line:
                obj = json.loads(line)
                d = obj.get("report", {}).get("data", {})
                mb = int(d.get("file_bytes", 0))
                mval, munit = fmt_bytes(mb)
                music_icon = os.path.join(cache_icon_dir, "com.apple.Music.png")
                music_obj = {
                    "name": "Music",
                    "icon": music_icon if os.path.isfile(music_icon) else "",
                    "tracks": int(d.get("tracks", 0)),
                    "albums": int(d.get("albums_with_tracks", 0)),
                    "artists": int(d.get("artists_with_tracks", 0)),
                    "duration_ms": int(d.get("duration_ms", 0)),
                    "bytes": mb,
                    "size": mval,
                    "unit": munit,
                }
                break
    except Exception:
        pass

books_obj = None
if rustunes_bin:
    books_list = []
    audiobooks_list = []
    try:
        bproc = subprocess.run(
            ["timeout", "8", rustunes_bin, "--device", udid, "books", "list", "--json"],
            capture_output=True,
            text=True,
            check=False,
        )
        raw_b = bproc.stdout
        jstart = raw_b.find("{")
        if jstart != -1:
            bdata = json.loads(raw_b[jstart:])
            books_list = bdata.get("books", []) or []
    except Exception:
        pass
    try:
        aproc = subprocess.run(
            ["timeout", "8", rustunes_bin, "--device", udid, "books", "list-audiobooks", "--json"],
            capture_output=True,
            text=True,
            check=False,
        )
        raw_a = aproc.stdout
        jstart = raw_a.find("{")
        if jstart != -1:
            adata = json.loads(raw_a[jstart:])
            audiobooks_list = adata.get("audiobooks", []) or []
    except Exception:
        pass

    epub_count = sum(1 for b in books_list if (b.get("extension") or "").lower() == "epub")
    pdf_count = sum(1 for b in books_list if (b.get("extension") or "").lower() == "pdf")
    ab_bytes = sum(int(a.get("file_size", 0) or 0) for a in audiobooks_list)
    ab_albums = len({(a.get("album") or "").strip() for a in audiobooks_list if (a.get("album") or "").strip()})
    ab_val, ab_unit = fmt_bytes(ab_bytes)
    books_icon = os.path.join(cache_icon_dir, "com.apple.iBooks.png")
    books_obj = {
        "name": "Books",
        "icon": books_icon if os.path.isfile(books_icon) else "",
        "count": len(books_list),
        "epub_count": epub_count,
        "pdf_count": pdf_count,
        "books": books_list,
        "audiobooks_count": len(audiobooks_list),
        "audiobooks_albums": ab_albums,
        "audiobooks_bytes": ab_bytes,
        "audiobooks_size": ab_val,
        "audiobooks_unit": ab_unit,
        "audiobooks": audiobooks_list,
    }

payload = {
    "udid": udid,
    "mount_path": mount_dir,
    "updated": int(time.time()),
    "total_bytes": total_bytes,
    "total_trash_bytes": total_trash_bytes,
    "dcim": dcim_obj,
    "music": music_obj,
    "books": books_obj,
    "apps": apps,
}

with open(tmp_out, "w", encoding="utf-8") as f:
    json.dump(payload, f, ensure_ascii=False, indent=2)
PYEOF

if [ -s "$TMP_OUT" ]; then
	mv -f "$TMP_OUT" "$OUT_FILE"
fi
