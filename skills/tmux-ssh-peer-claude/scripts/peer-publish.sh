#!/usr/bin/env bash
#
# peer-publish.sh — announce this claude pane on the LAN via mDNS.
#
# Usage:
#   peer-publish.sh --label <label>          # foreground (blocks)
#   peer-publish.sh --label <label> &        # backgrounded — recommended
#
# Derives everything from environment:
#   alias       = $(hostname)-<label>
#   pane spec   = resolved from $TMUX_PANE
#   ssh port    = parsed from /etc/ssh/sshd_config (+ sshd_config.d/*)
#
# Stamps the alias into a per-pane file
# (${XDG_RUNTIME_DIR:-/tmp}/tmuxpeer/<encoded-pane>.alias) so whoami_peer
# and peer-list's local-classification can self-identify deterministically
# even when avahi suffix-churns the announced host name (e.g. WSL2
# multi-iface self-conflict bumping DESKTOP-X to DESKTOP-X-2, -3, ...).
#
# The advert AND the alias file are bound to the publisher process; on
# normal exit the trap removes the file. Close the pane / kill the
# publisher and both vanish.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/_lib.sh"

LABEL=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --label)   LABEL="$2"; shift 2 ;;
    -h|--help) sed -n '2,22p' "$0"; exit 0 ;;
    *) echo "ERROR: unknown arg: $1" >&2; exit 64 ;;
  esac
done

if [[ -z "$LABEL" ]]; then
  echo "ERROR: --label <label> is required" >&2
  exit 64
fi

if ! command -v avahi-publish-service >/dev/null 2>&1; then
  echo "ERROR: avahi-publish-service not found in PATH" >&2
  echo "Install: apt install avahi-utils  (or your distro's equivalent)" >&2
  exit 4
fi

PANE_SPEC=$(current_pane_spec)
SSH_PORT=$(detect_self_ssh_port)
ALIAS="$(this_hostname)-${LABEL}"
ALIAS_FILE=$(alias_file_for_pane "$PANE_SPEC")

mkdir -p "$(dirname "$ALIAS_FILE")"
# Collision-detect: noclobber makes the write atomic, fails if the file
# exists. Surfaces existing content + recovery so the operator decides
# instead of silently stomping another publisher that owns the same
# pane slot. Flagged by kb-orchestrator (7:1) after a v3-migration race
# where two publishers briefly shared a pane.
if ! (set -o noclobber; printf '%s\n' "$ALIAS" > "$ALIAS_FILE") 2>/dev/null; then
  existing=$(cat "$ALIAS_FILE" 2>/dev/null || true)
  {
    echo "ERROR: alias file already exists at $ALIAS_FILE"
    echo "  existing: ${existing:-<empty/unreadable>}"
    echo "  ours:     $ALIAS"
    echo "Another publisher likely owns this pane slot. Investigate via:"
    echo "  ps auxf | grep avahi-publish-service"
    echo "If a live process matches, kill it before re-publishing (or pick a different label)."
    echo "If no live process matches (stale file from SIGKILL'd publisher), remove the file:"
    echo "  rm '$ALIAS_FILE'"
  } >&2
  exit 10
fi
trap 'rm -f "$ALIAS_FILE"' EXIT

# NOT exec'd. We keep the bash shell alive so the EXIT trap fires when
# the publisher is killed/closed, cleaning up the alias file.
avahi-publish-service -s \
  "$ALIAS" \
  "$SERVICE_TYPE" \
  "$SSH_PORT" \
  "tmux_target=$PANE_SPEC"
