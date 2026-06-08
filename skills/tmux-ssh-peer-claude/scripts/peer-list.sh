#!/usr/bin/env bash
#
# peer-list.sh — list live mDNS-advertised peers, excluding only the
# CURRENT pane's own advert (other panes on this host are valid peers
# and appear with transport=local).
#
# Output (tab-separated):
#   alias    transport    host:port    tmux_target

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/_lib.sh"

if ! command -v avahi-browse >/dev/null 2>&1; then
  echo "ERROR: avahi-browse not found in PATH" >&2
  exit 4
fi

LOCAL_HOST=$(this_hostname)

# Self-pane spec (only set if we're in tmux). Used to filter out our
# OWN advert from the listing — but not other same-host panes.
SELF_PANE=""
if [[ -n "${TMUX_PANE:-}" ]]; then
  SELF_PANE=$(tmux display-message -t "$TMUX_PANE" -p '#{session_name}:#{window_index}.#{pane_index}' 2>/dev/null || true)
fi

# avahi-browse -p output (one "=" line per resolved service):
#   =;<iface>;<proto>;<name>;<type>;<domain>;<host>;<addr>;<port>;<txt>
# Collect rows into a buffer so we can emit a stderr nudge if empty
# without polluting stdout (stdout stays machine-parseable for callers
# that pipe peer-list into awk/grep).
OUTPUT=$(
  avahi-browse -tprk "$SERVICE_TYPE" 2>/dev/null \
    | awk -F';' -v me="$LOCAL_HOST" -v self_pane="$SELF_PANE" '
        $1 == "=" && $3 == "IPv4" {
          host = $7
          port = $9
          host_short = host
          sub(/\.local\.?$/, "", host_short)
          transport = (host_short == me) ? "local" : "ssh"
          tmux_target = ""
          n = split($10, parts, /" "/)
          for (i = 1; i <= n; i++) {
            tok = parts[i]
            gsub(/^"|"$/, "", tok)
            if (tok ~ /^tmux_target=/) {
              sub(/^tmux_target=/, "", tok)
              tmux_target = tok
            }
          }
          # Skip OUR own advert (same host AND same pane spec).
          if (transport == "local" && self_pane != "" && tmux_target == self_pane) next
          printf "%s\t%s\t%s:%s\t%s\n", $4, transport, host, port, tmux_target
        }
      ' \
    | sort -u
)

if [[ -z "$OUTPUT" ]]; then
  echo "no peers visible — check avahi-daemon is running, at least one pane has run peer-publish.sh --label <x>, and the LAN allows mDNS multicast" >&2
else
  printf '%s\n' "$OUTPUT"
fi
