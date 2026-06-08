#!/usr/bin/env bash
#
# peer-list.sh — list live mDNS-advertised peers, excluding only the
# CURRENT pane's own advert (other panes on this host are valid peers
# and appear with transport=local).
#
# Output (tab-separated):
#   alias    transport    host:port    tmux_target
#
# Classification: an advert is "local" if a per-pane alias file exists
# at ${XDG_RUNTIME_DIR:-/tmp}/tmuxpeer/<encoded-target>.alias AND its
# content matches the advert's alias. This is robust to avahi host-name
# churn (the advert's host field may diverge from `hostname` if avahi
# bumped due to multi-iface self-conflict). Adverts without a matching
# local alias file are "ssh".

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/_lib.sh"

if ! command -v avahi-browse >/dev/null 2>&1; then
  echo "ERROR: avahi-browse not found in PATH" >&2
  exit 4
fi

# Self-pane spec (only set if we're in tmux). Used to filter out our
# OWN advert from the listing — but not other same-host panes.
SELF_PANE=""
if [[ -n "${TMUX_PANE:-}" ]]; then
  SELF_PANE=$(tmux display-message -t "$TMUX_PANE" -p '#{session_name}:#{window_index}.#{pane_index}' 2>/dev/null || true)
fi

# Stage 1: awk extracts (alias, host, port, tmux_target) per advert.
RAW=$(
  avahi-browse -tprk "$SERVICE_TYPE" 2>/dev/null \
    | awk -F';' '
        $1 == "=" && $3 == "IPv4" {
          host = $7
          port = $9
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
          printf "%s\t%s\t%s\t%s\n", $4, host, port, tmux_target
        }
      '
)

# Stage 2: shell loop classifies local-vs-ssh via alias-file lookup +
# content match, then filters out our own pane.
declare -a ROWS=()
while IFS=$'\t' read -r alias host port tmux_target; do
  [[ -z "$alias" ]] && continue
  alias_file=$(alias_file_for_pane "$tmux_target")
  transport="ssh"
  if [[ -f "$alias_file" ]] && [[ "$(<"$alias_file")" == "$alias" ]]; then
    transport="local"
  fi
  # Skip OUR own advert (local AND same pane spec as ours).
  if [[ "$transport" == "local" && -n "$SELF_PANE" && "$tmux_target" == "$SELF_PANE" ]]; then
    continue
  fi
  ROWS+=("$(printf '%s\t%s\t%s:%s\t%s' "$alias" "$transport" "$host" "$port" "$tmux_target")")
done <<< "$RAW"

if [[ ${#ROWS[@]} -eq 0 ]]; then
  echo "no peers visible — check avahi-daemon is running, at least one pane has run peer-publish.sh --label <x>, and the LAN allows mDNS multicast" >&2
else
  printf '%s\n' "${ROWS[@]}" | sort -u
fi
