#!/bin/bash
#{{{
#  Conky NextGen Framework
#  Author: István Molnár
#  GitHub: https://github.com/molnari811023/conky-nextgen
#  Description: Modular Conky UI framework (Lua engine + Bash backend)
#}}}
#{{{
# ## fetch_all — orchestrator for all fetch sub-scripts
#
# Sources common.sh together with the weather, alerts, maps, nowplaying,
# network and google fetchers and dispatches them based on the first
# command-line argument (default `all`). In `all` mode weather, alerts, maps
# and nowplaying run sequentially while google, ping and ipinfo run as
# parallel background jobs, then waits for them.
#
# **What it does:**
# - Sources every fetch module so their functions are available
# - `all`: fetch_weather, fetch_alerts, fetch_maps, fetch_nowplaying,
#   then fetch_google / fetch_ping / fetch_ipinfo in parallel
# - `weather`, `alerts`, `map`, `nowplaying`, `network`, `google`: run only
#   the matching fetcher
# - Any other argument is passed as a city to fetch_weather
#
# **Environment/requirements:** depends on common.sh and the sourced
# fetch scripts
#}}}
if [[ "${BASH_SOURCE[0]}" == "${0}" ]] && [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
	cat <<'EOF'
Usage: fetch_all.sh [TARGET | CITY]

Run all Conky NextGen background fetchers or a single target.

Targets:
  all           Run weather, alerts, maps, nowplaying, then google, icloud,
                antigravity, network and updates in parallel (default)
  weather       Run fetch_weather
  alerts        Run fetch_alerts
  map [ZOOM]    Run fetch_maps (zoom 5..7, default: 7)
  nowplaying    Run fetch_nowplaying
  network       Run ping and ipinfo in parallel
  google        Run fetch_google
  icloud        Run fetch_icloud
  antigravity   Run fetch_antigravity
  <CITY>        Fetch weather for the specified city name

Options:
  -h, --help    Show this help message and exit
EOF
	exit 0
fi

_SCRIPT_DIR="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
source "$_SCRIPT_DIR/common.sh"
source "$_SCRIPT_DIR/fetch_weather.sh"
source "$_SCRIPT_DIR/fetch_alerts.sh"
source "$_SCRIPT_DIR/fetch_maps.sh"
source "$_SCRIPT_DIR/fetch_nowplaying.sh"
source "$_SCRIPT_DIR/fetch_network.sh"
source "$_SCRIPT_DIR/fetch_google.sh"
source "$_SCRIPT_DIR/fetch_icloud.sh"
source "$_SCRIPT_DIR/fetch_antigravity.sh"

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
	MODE="${1:-all}"

	case "$MODE" in
	all)
		fetch_weather "${2:-Vienna}"
		fetch_alerts
		fetch_maps "${3:-7}"
		fetch_nowplaying
		fetch_google &
		fetch_icloud &
		fetch_antigravity &
		fetch_ping &
		fetch_ipinfo &
		[ -f "$_SCRIPT_DIR/updates.sh" ] && "$_SCRIPT_DIR/updates.sh" &
		wait
		;;
	weather)
		fetch_weather "${2:-Vienna}"
		;;
	updates)
		[ -f "$_SCRIPT_DIR/updates.sh" ] && exec "$_SCRIPT_DIR/updates.sh" "$@"
		;;
	google)
		fetch_google
		;;
	icloud)
		shift
		fetch_icloud "$@"
		;;
	antigravity)
		fetch_antigravity
		;;
	space)
		;;
	alerts)
		fetch_alerts
		;;
	map)
		fetch_maps "${2:-7}"
		;;
	nowplaying)
		fetch_nowplaying
		;;
	network)
		fetch_ping &
		fetch_ipinfo &
		wait
		;;
	*)
		fetch_weather "$*"
		;;
	esac
fi
