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
# The advert, the alias file, and a sidecar lock file (held exclusively
# via flock for the lifetime of this bash process) are all bound to the
# publisher process. On normal exit the trap removes the files; on
# SIGKILL or parent-session death the kernel auto-releases the lock and
# the next publisher takes over without manual cleanup.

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

if ! command -v flock >/dev/null 2>&1; then
  echo "ERROR: flock(1) not found in PATH (install util-linux)" >&2
  exit 4
fi

PANE_SPEC=$(current_pane_spec)
SSH_PORT=$(detect_self_ssh_port)
ALIAS="$(this_hostname)-${LABEL}"
ALIAS_FILE=$(alias_file_for_pane "$PANE_SPEC")
LOCK_FILE="${ALIAS_FILE%.alias}.lock"

mkdir -p "$(dirname "$ALIAS_FILE")"
# Flock-based exclusive pane ownership. Open the lock file and acquire
# an exclusive non-blocking lock; the lock is held for the lifetime of
# THIS bash process and is auto-released by the kernel when the process
# exits for any reason — including SIGKILL and parent-claude-session
# death (compact/crash), which the v3.2 noclobber design could not
# recover from without manual `rm`. If the lock is already held, a live
# publisher owns this pane slot — hard-fail with existing content +
# recovery, no --force escape hatch.
exec {LOCK_FD}>"$LOCK_FILE"
if ! flock -nx "$LOCK_FD"; then
  existing=$(cat "$ALIAS_FILE" 2>/dev/null || true)
  {
    echo "ERROR: another live publisher owns this pane slot"
    echo "  lock:     $LOCK_FILE"
    echo "  existing: ${existing:-<no alias file>}"
    echo "  ours:     $ALIAS"
    echo "The lock holder's process is still alive. Find + kill it:"
    echo "  ps auxf | grep avahi-publish-service"
    echo "Then re-run peer-publish.sh (the lock auto-releases on process exit)."
  } >&2
  exit 10
fi

# Lock acquired — overwrite any stale alias content (a lingering file
# without a live lock holder is from a dead publisher; its lock was
# already auto-released, so overwriting is safe and explicit).
printf '%s\n' "$ALIAS" > "$ALIAS_FILE"
trap 'rm -f "$ALIAS_FILE" "$LOCK_FILE"' EXIT

# NOT exec'd. We keep the bash shell alive so the EXIT trap fires when
# the publisher is killed/closed, cleaning up the alias + lock files.
# Close LOCK_FD in the child via {LOCK_FD}>&- so the lock is bound to
# THIS bash only — otherwise an orphaned avahi-publish-service (e.g.
# SIGKILL on bash with child surviving) would inherit the FD and keep
# the lock held, defeating the kernel auto-release semantics.
avahi-publish-service -s \
  "$ALIAS" \
  "$SERVICE_TYPE" \
  "$SSH_PORT" \
  "tmux_target=$PANE_SPEC" \
  {LOCK_FD}>&-
