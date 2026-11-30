#!/usr/bin/env bash
#{{{
#  Conky NextGen Framework
#  Author: István Molnár
#  GitHub: https://github.com/molnari811023/conky-nextgen
#  Description: Modular Conky UI framework (Lua engine + Bash backend)
#}}}
# conky_check.sh — List all conky processes with state info.
# Usage: watch -n2 bash ~/.conky/sh/conky_check.sh
#{{{
# ## conky_check — conky process & designer PID health checker
#
# Scans /proc for running conky processes and prints each one with its PID,
# PPID, decoded process state (running/sleeping/zombie/stopped), start time
# and command line. It also reports the tracked PID file written by the conky
# designer (/tmp/conky_preview/conky.pid) and any "pid is …" line found in
# ~/.conky/tmp/conky.log.
#
# **What it does:**
# - Iterates /proc/[0-9]* and matches processes whose comm is `conky`
# - Decodes each process's state from /proc/PID/stat and command line
# - Prints a summary, or a notice when no conky processes are found
# - Reports the designer PID file and the PID (if any) in the conky log
#
# **Environment/requirements:** standard /proc userland tools
#}}}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]] && [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
	cat <<'EOF'
Usage: conky_check.sh

List all running Conky processes with PID, PPID, state, start time, command
line, and designer preview PID info.

Options:
  -h, --help    Show this help message and exit
EOF
	exit 0
fi

echo "=== Conky processes ==="
found=0
for pid in /proc/[0-9]*; do
    p="${pid##*/}"
    comm=$(cat /proc/$p/comm 2>/dev/null) || continue
    [ "$comm" = "conky" ] || continue
    found=1
    state=$(awk '{print $3}' /proc/$p/stat 2>/dev/null)
    ppid=$(awk '{print $4}' /proc/$p/stat 2>/dev/null)
    start=$(stat -c %Y /proc/$p 2>/dev/null)
    starttime=$(date -d "@$start" '+%H:%M:%S' 2>/dev/null)
    cmdline=$(cat /proc/$p/cmdline 2>/dev/null | tr '\0' ' ')
    # state: R=running, S=sleeping, Z=zombie, T=stopped
    case "$state" in
        Z) label="ZOMBIE (defunct)";;
        S) label="sleeping";;
        R) label="running";;
        T) label="stopped";;
        *) label="$state";;
    esac
    echo "  PID=$p  PPID=$ppid  state=$label  started=$starttime"
    echo "    cmd: ${cmdline:-(empty — zombie)}"
done
if [ $found -eq 0 ]; then
    echo "  (no conky processes found)"
fi

echo ""
echo "=== Designer PID files ==="
if [ -f /tmp/conky_preview/conky.pid ]; then
    echo "  /tmp/conky_preview/conky.pid: $(cat /tmp/conky_preview/conky.pid 2>/dev/null)"
fi
# Also check the designer log for PID
log="$HOME/.conky/tmp/conky.log"
if [ -f "$log" ]; then
    pid_line=$(grep -o 'pid is [0-9]*' "$log" 2>/dev/null | tail -1)
    echo "  log says: $pid_line"
fi
