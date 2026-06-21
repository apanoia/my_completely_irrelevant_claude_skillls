#!/usr/bin/env bash
#
# peer-broadcast.sh — send ONE message to EVERY live peer (best-effort
# fan-out over peer-list.sh, which already excludes this pane's own
# advert). Each peer receives the same envelope, marked as a broadcast
# so the recipient can tell it from a targeted DM:
#
#   <<from:<my-alias> broadcast>>
#   <body>
#   <<end>>
#
# Usage:
#   peer-broadcast.sh [-f <file>]
#   echo "heads up, all" | peer-broadcast.sh
#
# Best-effort, sequential: a peer that is busy (real queued input),
# showing a modal dialog, or unreachable is SKIPPED (its detailed reason
# prints to stderr) and the fan-out continues to the next peer. A ✓/✗
# line is emitted per peer plus a final tally. Exit 0 if every visible
# peer was delivered (or there are no peers); non-zero if any was skipped.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/_lib.sh"

BODY_FILE=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    -f)        BODY_FILE="$2"; shift 2 ;;
    -h|--help) sed -n '2,20p' "$0"; exit 0 ;;
    *) echo "ERROR: unknown arg: $1" >&2; exit 64 ;;
  esac
done

# My own alias — hard-fails if this pane never ran peer-publish.sh.
ME=$(whoami_peer)

# Read the body ONCE (stdin can't be re-read per peer); reused for all.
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
  echo "ERROR: empty body, refusing to broadcast" >&2
  exit 1
fi

ENVELOPE=$'<<from:'"$ME"$' broadcast>>\n'"$BODY"$'\n<<end>>'

# peer-list.sh enumerates every peer except this pane; empty output means
# no peers are visible (it already prints a diagnostic to stderr).
PEERS=$("$SCRIPT_DIR/peer-list.sh") || true
if [[ -z "$PEERS" ]]; then
  echo "no peers visible — nothing to broadcast" >&2
  exit 0
fi

ok=0
fail=0
while IFS=$'\t' read -r alias transport hostport tmux_target; do
  [[ -z "$alias" ]] && continue
  host="${hostport%:*}"
  port="${hostport##*:}"
  # `if` suppresses set -e inside send_envelope_to_peer (by design — it
  # returns explicitly on every failure path), so a skipped peer does not
  # abort the fan-out.
  if send_envelope_to_peer "$transport" "$host" "$port" "$tmux_target" "$ENVELOPE"; then
    echo "  ✓ $alias ($transport)" >&2
    ok=$((ok + 1))
  else
    echo "  ✗ $alias ($transport) — skipped (busy / modal / unreachable; see error above)" >&2
    fail=$((fail + 1))
  fi
done <<< "$PEERS"

echo "broadcast: $ok delivered, $fail skipped" >&2
[[ "$fail" -eq 0 ]]
