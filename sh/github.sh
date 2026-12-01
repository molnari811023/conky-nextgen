#!/bin/bash
#{{{
#  Conky NextGen Framework
#  Author: István Molnár
#  GitHub: https://github.com/molnari811023/conky-nextgen
#  Description: Modular Conky UI framework (Lua engine + Bash backend)
#}}}
#{{{
# ## github — Multi-repo GitHub telemetry & 14-day traffic fetcher via `gh` CLI
#
# Reads tracked `owner/repo` entries from `~/.config/conky-nextgen/github.conf`
# (or `--repo`), queries `gh api` for repo stats, 14-day clones/views (filling
# missing 0-count days), and top referrers, and atomically writes `$TMP_DIR/github.json`.
#}}}

show_help() {
	cat <<'EOF'
Usage: github.sh [OPTIONS]

Fetch GitHub repository statistics, 14-day clones/views traffic, and top
referrers using the authenticated `gh` CLI, and write JSON to $TMP_DIR/github.json.

Options:
  -r, --repo <owner/repo>    Fetch only this repository (can be repeated)
  -c, --config <file>        Use custom repo list config
                             (default: ~/.config/conky-nextgen/github.conf)
  -o, --out <file>           Output JSON path (default: $TMP_DIR/github.json)
  --add <owner/repo>         Add a repository to the config file and exit
  --remove <owner/repo>      Remove a repository from the config file and exit
  --list                     List configured repositories and exit
  -h, --help                 Show this help message and exit

Config file format (~/.config/conky-nextgen/github.conf):
  One `owner/repo` per line. Blank lines and `#` comments are ignored.
  Example:
    molnari811023/conky-nextgen
    molnari811023/arch-repo

Examples:
  github.sh
  github.sh --add molnari811023/arch-repo
  github.sh --repo molnari811023/conky-nextgen --out /tmp/gh.json
EOF
}

CLI_REPOS=()
CONF_FILE=""
OUT_FILE=""
ACTION="fetch"
ACTION_ARG=""

while [[ $# -gt 0 ]]; do
	case "$1" in
		-h|--help)
			show_help
			exit 0
			;;
		-r|--repo)
			[[ $# -lt 2 ]] && { echo "Error: $1 requires owner/repo" >&2; exit 2; }
			CLI_REPOS+=("$2")
			shift 2
			;;
		--repo=*)
			CLI_REPOS+=("${1#*=}")
			shift
			;;
		-c|--config)
			[[ $# -lt 2 ]] && { echo "Error: $1 requires a file path" >&2; exit 2; }
			CONF_FILE="$2"
			shift 2
			;;
		--config=*)
			CONF_FILE="${1#*=}"
			shift
			;;
		-o|--out)
			[[ $# -lt 2 ]] && { echo "Error: $1 requires an output path" >&2; exit 2; }
			OUT_FILE="$2"
			shift 2
			;;
		--out=*)
			OUT_FILE="${1#*=}"
			shift
			;;
		--add)
			[[ $# -lt 2 ]] && { echo "Error: $1 requires owner/repo" >&2; exit 2; }
			ACTION="add"
			ACTION_ARG="$2"
			shift 2
			;;
		--remove)
			[[ $# -lt 2 ]] && { echo "Error: $1 requires owner/repo" >&2; exit 2; }
			ACTION="remove"
			ACTION_ARG="$2"
			shift 2
			;;
		--list)
			ACTION="list"
			shift
			;;
		*)
			echo "Error: Unknown option '$1' (use --help)" >&2
			exit 2
			;;
	esac
done

_SELF_DIR="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
source "$_SELF_DIR/common.sh"

CONF_FILE="${CONF_FILE:-$CONFIG_DIR/github.conf}"
OUT_FILE="${OUT_FILE:-$TMP_DIR/github.json}"
TMP_OUT="${OUT_FILE}.tmp"
LOCK_FILE="${OUT_FILE}.lock"

ensure_default_conf() {
	if [[ -f "$CONF_FILE" ]]; then
		return 0
	fi
	mkdir -p "$(dirname "$CONF_FILE")"
	local default_repo="molnari811023/conky-nextgen"
	if command -v gh >/dev/null 2>&1; then
		local first_repo
		first_repo="$(gh api user/repos --jq '.[0].full_name' 2>/dev/null || true)"
		if [[ -n "$first_repo" && "$first_repo" != "null" ]]; then
			default_repo="$first_repo"
		fi
	fi
	cat > "$CONF_FILE" <<EOF
# Conky NextGen — GitHub repositories to track (one owner/repo per line)
$default_repo
EOF
}

read_conf_repos() {
	ensure_default_conf
	local line
	while IFS= read -r line || [[ -n "$line" ]]; do
		line="${line%%#*}"
		line="$(echo "$line" | xargs)"
		[[ -n "$line" ]] && printf '%s\n' "$line"
	done < "$CONF_FILE"
}

case "$ACTION" in
	list)
		read_conf_repos
		exit 0
		;;
	add)
		ensure_default_conf
		if grep -qxF "$ACTION_ARG" "$CONF_FILE" 2>/dev/null; then
			echo "Already configured: $ACTION_ARG"
		else
			printf '%s\n' "$ACTION_ARG" >> "$CONF_FILE"
			echo "Added: $ACTION_ARG"
		fi
		exit 0
		;;
	remove)
		ensure_default_conf
		{ grep -vxF "$ACTION_ARG" "$CONF_FILE" || true; } > "${CONF_FILE}.tmp" && mv -f "${CONF_FILE}.tmp" "$CONF_FILE"
		echo "Removed: $ACTION_ARG"
		exit 0
		;;
esac

if ! command -v gh >/dev/null 2>&1; then
	echo "Error: 'gh' (github-cli) is not installed." >&2
	exit 1
fi

REPOS=()
if [[ ${#CLI_REPOS[@]} -gt 0 ]]; then
	REPOS=("${CLI_REPOS[@]}")
else
	mapfile -t REPOS < <(read_conf_repos)
fi

if [[ ${#REPOS[@]} -eq 0 ]]; then
	echo "Error: No repositories configured in $CONF_FILE" >&2
	exit 1
fi

exec 9>"$LOCK_FILE"
if ! flock -n 9; then
	exit 0
fi

python3 - "$TMP_OUT" "${REPOS[@]}" <<'PYEOF'
import datetime
import json
import subprocess
import sys
import time

tmp_out = sys.argv[1]
repos_in = sys.argv[2:]

def gh_api(endpoint):
    proc = subprocess.run(
        ["gh", "api", endpoint],
        capture_output=True,
        text=True,
        timeout=15,
        check=False,
    )
    if proc.returncode != 0 or not proc.stdout.strip():
        return None
    try:
        return json.loads(proc.stdout)
    except json.JSONDecodeError:
        return None

def build_14_days(raw_entries):
    # GitHub returns ISO timestamps like "2026-11-30T00:00:00Z"; fill all 14 days ending today (UTC)
    by_day = {}
    for item in raw_entries or []:
        ts = item.get("timestamp", "")[:10]
        if ts:
            by_day[ts] = {
                "count": int(item.get("count", 0) or 0),
                "uniques": int(item.get("uniques", 0) or 0),
            }
    today = datetime.datetime.now(datetime.timezone.utc).date()
    days = []
    for offset in range(13, -1, -1):
        d = today - datetime.timedelta(days=offset)
        iso = d.isoformat()
        vals = by_day.get(iso, {"count": 0, "uniques": 0})
        days.append({
            "iso": iso,
            "date": d.strftime("%m/%d"),
            "count": vals["count"],
            "uniques": vals["uniques"],
        })
    return days

repos_out = []
by_repo = {}

for slug in repos_in:
    slug = slug.strip().strip("/")
    if "/" not in slug:
        continue
    owner, name = slug.split("/", 1)
    meta = gh_api(f"repos/{slug}")
    if not meta:
        continue

    clones = gh_api(f"repos/{slug}/traffic/clones")
    views = gh_api(f"repos/{slug}/traffic/views")
    refs = gh_api(f"repos/{slug}/traffic/popular/referrers")

    traffic_ok = clones is not None or views is not None
    clones_obj = {
        "count": int((clones or {}).get("count", 0) or 0),
        "uniques": int((clones or {}).get("uniques", 0) or 0),
        "daily": build_14_days((clones or {}).get("clones", [])),
    }
    views_obj = {
        "count": int((views or {}).get("count", 0) or 0),
        "uniques": int((views or {}).get("uniques", 0) or 0),
        "daily": build_14_days((views or {}).get("views", [])),
    }
    ref_list = []
    for r in (refs or [])[:5]:
        ref_list.append({
            "referrer": r.get("referrer", ""),
            "count": int(r.get("count", 0) or 0),
            "uniques": int(r.get("uniques", 0) or 0),
        })

    entry = {
        "repo": slug,
        "owner": owner,
        "name": name,
        "stars": int(meta.get("stargazers_count", 0) or 0),
        "forks": int(meta.get("forks_count", 0) or 0),
        "watchers": int(meta.get("subscribers_count", 0) or 0),
        "open_issues": int(meta.get("open_issues_count", 0) or 0),
        "pushed_at": meta.get("pushed_at", ""),
        "traffic_ok": traffic_ok,
        "clones_14d": clones_obj,
        "views_14d": views_obj,
        "referrers": ref_list,
    }
    repos_out.append(entry)
    by_repo[slug] = entry

payload = {
    "updated": int(time.time()),
    "repos": repos_out,
    "by_repo": by_repo,
}

with open(tmp_out, "w", encoding="utf-8") as f:
    json.dump(payload, f, ensure_ascii=False)
PYEOF

if [[ -s "$TMP_OUT" ]]; then
	mv -f "$TMP_OUT" "$OUT_FILE"
fi
