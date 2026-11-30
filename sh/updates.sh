#!/bin/bash
# Conky NextGen — update check dispatcher
if [[ "${BASH_SOURCE[0]}" == "${0}" ]] && [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
	cat <<'EOF'
Usage: updates.sh

Auto-detect package manager (Arch pacman or Debian/Ubuntu apt) and dispatch
to fetch_updates.sh or fetch_updates_ubuntu.sh.

Options:
  -h, --help    Show this help message and exit
EOF
	exit 0
fi

SCRIPT_DIR="$(dirname "$(readlink -f "$0")")"

if command -v pacman >/dev/null 2>&1; then
    exec "$SCRIPT_DIR/fetch_updates.sh" "$@"
elif command -v apt-get >/dev/null 2>&1 || command -v apt >/dev/null 2>&1; then
    exec "$SCRIPT_DIR/fetch_updates_ubuntu.sh" "$@"
fi
