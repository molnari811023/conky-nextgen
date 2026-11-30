#!/bin/bash
#{{{
#  Conky NextGen Framework
#  Author: István Molnár
#  GitHub: https://github.com/molnari811023/conky-nextgen
#  Description: Modular Conky UI framework (Lua engine + Bash backend)
#}}}
#{{{
# ## fetch_network — network metrics fetcher
#
# Defines fetch_ping() and fetch_ipinfo(), which collect connectivity and
# public-IP data. fetch_ping pings 1.1.1.1 three times and saves the raw
# output, while fetch_ipinfo downloads the ipinfo.io geolocation JSON. Both
# write into TMP_DIR; running the script standalone launches the two in
# parallel and waits.
#
# **What it does:**
# - fetch_ping(): ping probe → $TMP_DIR/network_ping.json
# - fetch_ipinfo(): over HTTPS → $TMP_DIR/network_ip.json
# - When run directly, starts both fetchers as background jobs
#
# **Environment/requirements:** needs common.sh (curl_cmd, TMP_DIR) and
# the system `ping` command
#}}}
if [[ "${BASH_SOURCE[0]}" == "${0}" ]] && [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
	cat <<'EOF'
Usage: fetch_network.sh

Run ping probe (1.1.1.1) and ipinfo.io lookup in parallel, writing
$TMP_DIR/network_ping.json and $TMP_DIR/network_ip.json.

Options:
  -h, --help    Show this help message and exit
EOF
	exit 0
fi

_SCRIPT_DIR="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
source "$_SCRIPT_DIR/common.sh"

NETWORK_DIR="$TMP_DIR"

fetch_ping() {
	local out="$NETWORK_DIR/network_ping.json"
	ping -c 3 -q 1.1.1.1 2>/dev/null > "$out.tmp" || true
	mv "$out.tmp" "$out"
	if [ "$NETWORK_DIR" != "$HOME/.conky/tmp" ] && [ -f "$out" ]; then
		mkdir -p "$HOME/.conky/tmp" 2>/dev/null || true
		cp -f "$out" "$HOME/.conky/tmp/network_ping.json" 2>/dev/null || true
	fi
}

fetch_ipinfo() {
	local out="$NETWORK_DIR/network_ip.json"
	curl_cmd "https://ipinfo.io/json" > "$out.tmp" || { rm -f "$out.tmp"; return 1; }
	[ -s "$out.tmp" ] || { rm -f "$out.tmp"; return 1; }
	mv "$out.tmp" "$out"
	if [ "$NETWORK_DIR" != "$HOME/.conky/tmp" ] && [ -f "$out" ]; then
		mkdir -p "$HOME/.conky/tmp" 2>/dev/null || true
		cp -f "$out" "$HOME/.conky/tmp/network_ip.json" 2>/dev/null || true
	fi
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
	fetch_ping &
	fetch_ipinfo &
	wait
fi
