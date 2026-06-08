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

# Verify-empty-first: capture the peer's pane (with -e to preserve ANSI
# so verify_peer_empty can distinguish autocomplete ghost-text from real
# queued input) and decide whether to paste.
case "$TRANSPORT" in
  local) PEER_CAPTURE=$(tmux capture-pane -t "$TMUX_TARGET" -p -e) ;;
  ssh)   PEER_CAPTURE=$(ssh -o BatchMode=yes -p "$PORT" "$HOST" tmux capture-pane -t "$TMUX_TARGET" -p -e) ;;
esac
verify_peer_empty "$PEER_CAPTURE" || exit $?

case "$TRANSPORT" in
  local)
    TMP=$(mktemp /tmp/tmux-ssh-peer.XXXXXX)
    trap 'rm -f "$TMP"' EXIT
    printf '%s' "$ENVELOPE" > "$TMP"
    tmux load-buffer "$TMP"
    tmux paste-buffer -t "$TMUX_TARGET"
    sleep 1
    tmux send-keys -t "$TMUX_TARGET" Enter
    ;;
  ssh)
    printf '%s' "$ENVELOPE" | ssh -o BatchMode=yes -p "$PORT" "$HOST" "
      set -euo pipefail
      tmp=\$(mktemp /tmp/tmux-ssh-peer.XXXXXX)
      cat > \"\$tmp\"
      tmux load-buffer \"\$tmp\"
      tmux paste-buffer -t '$TMUX_TARGET'
      sleep 1
      tmux send-keys -t '$TMUX_TARGET' Enter
      rm -f \"\$tmp\"
    "
    ;;
  *)
    echo "ERROR: unknown transport '$TRANSPORT' for peer '$TO'" >&2
    exit 6
    ;;
esac
