#!/bin/bash
#{{{
#  Conky NextGen Framework
#  Author: István Molnár
#  GitHub: https://github.com/molnari811023/conky-nextgen
#  Description: Modular Conky UI framework (Lua engine + Bash backend)
#}}}
#{{{
# ## fetch_home_tree — Hierarchical directory size tree for Sunburst / Treemap
#
# Scans ROOT_DIR (default: $HOME) up to MAX_DEPTH (default: 4) using Python
# os.scandir (disk blocks, hardlink dedup, mount/virtual-fs exclusions) and
# writes an atomic tree JSON for `draw/sunburst.lua` and `draw/treemap.lua`.
#}}}

show_help() {
	cat <<'EOF'
Usage: fetch_home_tree.sh [OPTIONS] [ROOT_DIR] [MAX_DEPTH] [OUT_FILE]

Scan a directory tree (default: $HOME) and write a hierarchical JSON file
for the Conky NextGen Sunburst and Treemap drawers.

Options:
  -d, --dir <PATH>       Root directory to scan (default: $HOME)
  -m, --depth <1-5>      Maximum recursion depth (default: 4)
  -o, --out <FILE>       Output JSON file (default: $TMP_DIR/home_tree.json)
  -x, --exclude <PATHS>  Extra colon-separated paths to skip
                         (default excludes: /dev:/proc:/sys:/run:/root)
  -h, --help             Show this help message and exit

Positional arguments (optional, for compatibility):
  ROOT_DIR               Same as --dir
  MAX_DEPTH              Same as --depth
  OUT_FILE               Same as --out

Examples:
  fetch_home_tree.sh
  fetch_home_tree.sh --dir /var --depth 3 --out /tmp/var_tree.json
  fetch_home_tree.sh -d / -m 2 -x /mnt:/media -o /tmp/root_tree.json
EOF
}

ROOT_DIR=""
MAX_DEPTH=""
OUT_FILE=""
EXTRA_EXCLUDE=""
POSITIONAL=()

while [[ $# -gt 0 ]]; do
	case "$1" in
		-h|--help)
			show_help
			exit 0
			;;
		-d|--dir)
			[[ $# -lt 2 ]] && { echo "Error: $1 requires a directory path" >&2; exit 2; }
			ROOT_DIR="$2"
			shift 2
			;;
		--dir=*)
			ROOT_DIR="${1#*=}"
			shift
			;;
		-m|--depth)
			[[ $# -lt 2 ]] && { echo "Error: $1 requires a depth (1-5)" >&2; exit 2; }
			MAX_DEPTH="$2"
			shift 2
			;;
		--depth=*)
			MAX_DEPTH="${1#*=}"
			shift
			;;
		-o|--out)
			[[ $# -lt 2 ]] && { echo "Error: $1 requires an output file path" >&2; exit 2; }
			OUT_FILE="$2"
			shift 2
			;;
		--out=*)
			OUT_FILE="${1#*=}"
			shift
			;;
		-x|--exclude)
			[[ $# -lt 2 ]] && { echo "Error: $1 requires colon-separated paths" >&2; exit 2; }
			EXTRA_EXCLUDE="${EXTRA_EXCLUDE:+${EXTRA_EXCLUDE}:}$2"
			shift 2
			;;
		--exclude=*)
			EXTRA_EXCLUDE="${EXTRA_EXCLUDE:+${EXTRA_EXCLUDE}:}${1#*=}"
			shift
			;;
		--)
			shift
			POSITIONAL+=("$@")
			break
			;;
		-*)
			echo "Error: Unknown option '$1' (use --help)" >&2
			exit 2
			;;
		*)
			POSITIONAL+=("$1")
			shift
			;;
	esac
done

_SELF_DIR="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
source "$_SELF_DIR/common.sh"

ROOT_DIR="${ROOT_DIR:-${POSITIONAL[0]:-$HOME}}"
MAX_DEPTH="${MAX_DEPTH:-${POSITIONAL[1]:-4}}"
OUT_FILE="${OUT_FILE:-${POSITIONAL[2]:-$TMP_DIR/home_tree.json}}"
TMP_OUT="${OUT_FILE}.tmp"
LOCK_FILE="${OUT_FILE}.lock"

if [[ ! -d "$ROOT_DIR" ]]; then
	echo "Error: Directory not found: $ROOT_DIR" >&2
	exit 1
fi

if [[ -n "$EXTRA_EXCLUDE" ]]; then
	export DISK_TREE_EXCLUDE="${DISK_TREE_EXCLUDE:+${DISK_TREE_EXCLUDE}:}${EXTRA_EXCLUDE}"
fi

exec 9>"$LOCK_FILE"
if ! flock -n 9; then
	exit 0
fi

python3 - "$ROOT_DIR" "$MAX_DEPTH" "$TMP_OUT" <<'PYEOF'
import json
import os
import sys
import time

root_dir = os.path.abspath(sys.argv[1])
max_depth = max(1, min(5, int(sys.argv[2])))
tmp_out = sys.argv[3]
root_dev = os.stat(root_dir).st_dev
deadline = time.monotonic() + 45.0
seen_inodes = set()

EXCLUDED_PATHS = {"/dev", "/proc", "/sys", "/run", "/root"}
extra_ex = os.environ.get("DISK_TREE_EXCLUDE", "")
if extra_ex:
    for p in extra_ex.split(":"):
        p = p.strip()
        if p:
            EXCLUDED_PATHS.add(os.path.abspath(p))

def is_excluded(path):
    return os.path.abspath(path) in EXCLUDED_PATHS

def file_disk_bytes(st):
    if st.st_nlink > 1:
        key = (st.st_dev, st.st_ino)
        if key in seen_inodes:
            return 0
        seen_inodes.add(key)
    blocks = getattr(st, "st_blocks", None)
    if blocks is not None and blocks >= 0:
        return blocks * 512
    return st.st_size

def fmt_bytes(b):
    if b >= 1073741824:
        return f"{b / 1073741824:.2f} GiB"
    if b >= 1048576:
        return f"{b / 1048576:.1f} MiB"
    if b >= 1024:
        return f"{b / 1024:.1f} KiB"
    return f"{int(b)} B"

def dir_size(path):
    total = 0
    has_subdir = False
    stack = [(path, True)]
    while stack:
        if time.monotonic() > deadline:
            break
        cur, is_top = stack.pop()
        if is_excluded(cur):
            continue
        try:
            with os.scandir(cur) as it:
                for entry in it:
                    try:
                        if is_excluded(entry.path):
                            continue
                        st = entry.stat(follow_symlinks=False)
                        if st.st_dev != root_dev:
                            continue
                        if entry.is_dir(follow_symlinks=False):
                            if os.path.ismount(entry.path):
                                continue
                            if is_top:
                                has_subdir = True
                            stack.append((entry.path, False))
                        else:
                            total += file_disk_bytes(st)
                    except OSError:
                        pass
        except OSError:
            pass
    return total, has_subdir

def scan_tree(path, depth):
    if time.monotonic() > deadline or is_excluded(path):
        return 0, []
    dir_entries = []
    file_entries = []
    try:
        with os.scandir(path) as it:
            for entry in it:
                try:
                    if is_excluded(entry.path):
                        continue
                    st = entry.stat(follow_symlinks=False)
                    if st.st_dev != root_dev:
                        continue
                    if entry.is_dir(follow_symlinks=False):
                        if os.path.ismount(entry.path):
                            continue
                        dir_entries.append((entry.name, entry.path))
                    else:
                        b = file_disk_bytes(st)
                        if b > 0:
                            file_entries.append((entry.name, entry.path, b))
                except OSError:
                    pass
    except OSError:
        return 0, []

    items = []
    total_bytes = 0

    for name, full_p, b in file_entries:
        total_bytes += b
        items.append({
            "label": name,
            "path": full_p,
            "value": b,
            "display_value": fmt_bytes(b),
            "is_file": True,
        })

    for name, full_p in dir_entries:
        if depth < max_depth:
            b, ch = scan_tree(full_p, depth + 1)
            total_bytes += b
            if b > 0:
                node = {
                    "label": name,
                    "path": full_p,
                    "value": b,
                    "display_value": fmt_bytes(b),
                }
                if ch:
                    node["children"] = ch
                items.append(node)
        else:
            b, can_drill = dir_size(full_p)
            total_bytes += b
            if b > 0:
                node = {
                    "label": name,
                    "path": full_p,
                    "value": b,
                    "display_value": fmt_bytes(b),
                }
                if can_drill:
                    node["can_drill"] = True
                items.append(node)

    items.sort(key=lambda x: -x["value"])
    max_slices = 12 if depth == 1 else 9
    kept = items[:max_slices]
    rest = items[max_slices:]

    if rest:
        other_b = sum(x["value"] for x in rest)
        if other_b > 0:
            kept.append({
                "label": f"Egyéb ({len(rest)})",
                "value": other_b,
                "display_value": fmt_bytes(other_b),
                "color": "#64748b",
            })

    return total_bytes, kept

root_bytes, children = scan_tree(root_dir, 1)

tree = {
    "label": os.path.basename(root_dir) or root_dir,
    "path": root_dir,
    "value": root_bytes,
    "center_label": fmt_bytes(root_bytes),
    "center_sublabel": root_dir,
    "updated": int(time.time()),
    "children": children,
}

with open(tmp_out, "w", encoding="utf-8") as f:
    json.dump(tree, f, ensure_ascii=False)
PYEOF

if [ -s "$TMP_OUT" ]; then
	mv -f "$TMP_OUT" "$OUT_FILE"
fi
