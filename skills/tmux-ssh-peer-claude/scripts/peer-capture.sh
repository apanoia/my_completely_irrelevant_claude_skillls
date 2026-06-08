#!/usr/bin/env bash
#
# peer-capture.sh — read the buffer of a peer's claude pane.
#
# Usage:
#   peer-capture.sh --to <alias>              # last 200 lines
#   peer-capture.sh --to <alias> -S <lines>   # custom scrollback depth

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/_lib.sh"

TO=""
SCROLL="-200"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --to)      TO="$2"; shift 2 ;;
    -S)        SCROLL="-$2"; shift 2 ;;
    -h|--help) sed -n '2,9p' "$0"; exit 0 ;;
    *) echo "ERROR: unknown arg: $1" >&2; exit 64 ;;
  esac
done

[[ -n "$TO" ]] || { echo "ERROR: --to <alias> is required" >&2; exit 64; }

LINE="$(resolve_peer "$TO")" || exit $?
IFS=$'\t' read -r ALIAS TRANSPORT HOSTPORT TMUX_TARGET <<<"$LINE"
HOST="${HOSTPORT%:*}"
PORT="${HOSTPORT##*:}"

case "$TRANSPORT" in
  local)
    tmux capture-pane -t "$TMUX_TARGET" -p -S "$SCROLL"
    ;;
  ssh)
    ssh -o BatchMode=yes -p "$PORT" "$HOST" \
        tmux capture-pane -t "$TMUX_TARGET" -p -S "$SCROLL"
    ;;
esac
