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
# The advert is bound to the publisher process; close the pane or kill
# the publisher and the advert vanishes.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/_lib.sh"

LABEL=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --label)   LABEL="$2"; shift 2 ;;
    -h|--help) sed -n '2,18p' "$0"; exit 0 ;;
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

exec avahi-publish-service -s \
  "$ALIAS" \
  "$SERVICE_TYPE" \
  "$SSH_PORT" \
  "tmux_target=$PANE_SPEC"
