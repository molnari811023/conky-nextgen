#!/bin/bash
#{{{
#  Conky NextGen Framework
#  Author: István Molnár
#  GitHub: https://github.com/molnari811023/conky-nextgen
#  Description: Modular Conky UI framework (Lua engine + Bash backend)
#}}}
#{{{
# ## fetch_alerts — MeteoAlarm weather alert fetcher
#
# Defines fetch_alerts(), which reads the city country code from
# $TMP_DIR/city.json (produced by the weather fetcher) and maps it to a
# MeteoAlarm feed slug. If no city file or no matching country slug exists,
# it removes any stale alerts.xml and returns early; otherwise it downloads
# the MeteoAlarm Atom feed into $TMP_DIR/alerts.xml.
#
# **What it does:**
# - Reads country code from $TMP_DIR/city.json
# - Maps the country code to a MeteoAlarm slug (or bails out silently)
# - Downloads the matching feed, writing $TMP_DIR/alerts.xml
# - Cleans up partial/empty downloads as alerts.xml.tmp
#
# **Environment/requirements:** needs common.sh (curl_cmd, log, TMP_DIR)
# and an existing $TMP_DIR/city.json
#}}}
if [[ "${BASH_SOURCE[0]}" == "${0}" ]] && [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
	cat <<'EOF'
Usage: fetch_alerts.sh

Download the MeteoAlarm Atom weather alert feed for the country in
$TMP_DIR/city.json into $TMP_DIR/alerts.xml.

Options:
  -h, --help    Show this help message and exit
EOF
	exit 0
fi

_SCRIPT_DIR="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
source "$_SCRIPT_DIR/common.sh"

fetch_alerts() {
	local cj="$TMP_DIR/city.json"
	if [ ! -f "$cj" ] && [ -f "$HOME/.conky/tmp/city.json" ]; then
		cj="$HOME/.conky/tmp/city.json"
	fi
	if [ ! -f "$cj" ]; then
		rm -f "$TMP_DIR/alerts.xml"
		return 0
	fi

	local cc=$(jq -r '.results[0].country_code' "$cj")
	declare -A SLUGS=(
		[AD]="andorra"             [AT]="austria"             [BE]="belgium"
		[BA]="bosnia-herzegovina"  [BG]="bulgaria"           [HR]="croatia"
		[CY]="cyprus"              [CZ]="czechia"            [DK]="denmark"
		[EE]="estonia"             [FI]="finland"            [FR]="france"
		[DE]="germany"             [GR]="greece"             [HU]="hungary"
		[IS]="iceland"             [IE]="ireland"            [IL]="israel"
		[IT]="italy"               [LV]="latvia"             [LT]="lithuania"
		[LU]="luxembourg"          [MT]="malta"              [MD]="moldova"
		[ME]="montenegro"          [NL]="netherlands"        [MK]="republic-of-north-macedonia"
		[NO]="norway"              [PL]="poland"             [PT]="portugal"
		[RO]="romania"             [RS]="serbia"             [SK]="slovakia"
		[SI]="slovenia"            [ES]="spain"              [SE]="sweden"
		[CH]="switzerland"         [UA]="ukraine"            [GB]="united-kingdom"
	)
	local slug="${SLUGS[$cc]}"

	if [ -z "$slug" ]; then
		rm -f "$TMP_DIR/alerts.xml"
		return 0
	fi

	log "[alerts] $cc → $slug"
	curl_cmd "https://feeds.meteoalarm.org/feeds/meteoalarm-legacy-atom-${slug}" >"$TMP_DIR/alerts.xml.tmp" || { rm -f "$TMP_DIR/alerts.xml.tmp"; log "[warn] Alerts download failed"; }
	[ -s "$TMP_DIR/alerts.xml.tmp" ] && mv "$TMP_DIR/alerts.xml.tmp" "$TMP_DIR/alerts.xml" || { rm -f "$TMP_DIR/alerts.xml.tmp"; log "[warn] Alerts empty response"; }
	log "[alerts] Done → alerts.xml"
	if [ "$TMP_DIR" != "$HOME/.conky/tmp" ] && [ -f "$TMP_DIR/alerts.xml" ]; then
		mkdir -p "$HOME/.conky/tmp" 2>/dev/null || true
		cp -f "$TMP_DIR/alerts.xml" "$HOME/.conky/tmp/alerts.xml" 2>/dev/null || true
	fi
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
	fetch_alerts "$@"
fi
