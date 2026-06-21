#!/usr/bin/env bash
#
# peer-send.sh — send a message to a peer's claude pane.
#
# Usage:
#   peer-send.sh --to <alias> [-f <file>]
#   echo "hello" | peer-send.sh --to <alias>
#
# Envelope:
#   <<from:<my-alias>>>
#   <body>
#   <<end>>
#
# My own alias is auto-discovered: peer-send.sh looks up the local mDNS
# advert whose tmux_target matches the current pane. Hard-fails if this
# pane hasn't run peer-publish.sh yet.
#
# Transport auto-selected from the peer's advert:
#   local-host advert  → direct tmux send-keys, no ssh
#   remote-host advert → ssh + tmux send-keys

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/_lib.sh"

TO=""
BODY_FILE=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --to)      TO="$2"; shift 2 ;;
    -f)        BODY_FILE="$2"; shift 2 ;;
    -h|--help) sed -n '2,21p' "$0"; exit 0 ;;
    *) echo "ERROR: unknown arg: $1" >&2; exit 64 ;;
  esac
done

if [[ -z "$TO" ]]; then
  echo "ERROR: --to <alias> is required" >&2
  exit 64
fi

ME=$(whoami_peer)

LINE=$(resolve_peer "$TO") || exit $?
IFS=$'\t' read -r ALIAS TRANSPORT HOSTPORT TMUX_TARGET <<<"$LINE"
HOST="${HOSTPORT%:*}"
PORT="${HOSTPORT##*:}"

if [[ -n "$BODY_FILE" ]]; then
  if [[ ! -f "$BODY_FILE" ]]; then
    echo "ERROR: body file not found: $BODY_FILE" >&2
    exit 1
  fi
  BODY=$(cat "$BODY_FILE")
else
  BODY=$(cat)
fi

if [[ -z "$BODY" ]]; then
  echo "ERROR: empty body, refusing to send" >&2
  exit 1
fi

ENVELOPE=$'<<from:'"$ME"$'>>\n'"$BODY"$'\n<<end>>'

# Delivery (capture → verify_peer_empty → paste/ssh) lives in _lib.sh's
# send_envelope_to_peer, shared verbatim with peer-broadcast.sh.
send_envelope_to_peer "$TRANSPORT" "$HOST" "$PORT" "$TMUX_TARGET" "$ENVELOPE" || exit $?
