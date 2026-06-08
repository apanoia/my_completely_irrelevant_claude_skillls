#!/usr/bin/env bash
#
# peer-up.sh — verify a discovered peer is reachable.
#
# Usage:
#   peer-up.sh --to <alias>
#
# Exit codes:
#   0   up
#   2   config error
#   5   peer not in mDNS adverts
#  10   ssh-fail (only for remote peers)
#  12   pane-missing

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/_lib.sh"

TO=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --to)      TO="$2"; shift 2 ;;
    -h|--help) sed -n '2,13p' "$0"; exit 0 ;;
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
    if ! tmux display-message -p -t "$TMUX_TARGET" '#{pane_id}' >/dev/null 2>&1; then
      echo "pane-missing: $TMUX_TARGET" >&2
      exit 12
    fi
    ;;
  ssh)
    if ! ssh -o BatchMode=yes -o ConnectTimeout=10 -p "$PORT" "$HOST" true 2>/dev/null; then
      echo "ssh-fail: $HOST:$PORT (BatchMode auth or network)" >&2
      exit 10
    fi
    if ! ssh -o BatchMode=yes -p "$PORT" "$HOST" \
           tmux display-message -p -t "$TMUX_TARGET" '#{pane_id}' >/dev/null 2>&1; then
      echo "pane-missing: $TMUX_TARGET on $HOST" >&2
      exit 12
    fi
    ;;
esac

echo "up: $TO ($TRANSPORT) → $HOST:$PORT $TMUX_TARGET"
