#!/usr/bin/env bash
#
# Common utilities sourced by all peer-* scripts. No config file —
# everything is derived from the environment (hostname, $TMUX_PANE,
# /etc/ssh/sshd_config).

set -euo pipefail

SERVICE_TYPE="_tmuxpeer._tcp"

# this_hostname — short hostname used as the base of every alias and to
# detect same-host adverts. `hostname` (not `hostname -f`) — mDNS names
# the host short too.
this_hostname() {
  hostname
}

# detect_self_ssh_port — parse the Port directive from sshd_config and
# any /etc/ssh/sshd_config.d/*.conf drop-ins. Hard-fails if no Port line
# is declared (per project rule: no hardcoded fallbacks).
detect_self_ssh_port() {
  local port files
  # nullglob: an unmatched glob expands to nothing instead of staying
  # literal (which would crash awk on a non-existent filename).
  shopt -s nullglob
  files=(/etc/ssh/sshd_config /etc/ssh/sshd_config.d/*.conf)
  shopt -u nullglob
  # FIRST-wins matches sshd_config(5) semantics: "for each parameter,
  # the first obtained value will be used." Earlier LAST-wins logic
  # diverged when Port appeared in both the main config and a drop-in;
  # diagnosed by the WSL2 inference peer (DESKTOP-DN94MQQ-infra) during
  # cross-host smoke. Include-position edge cases (where the position of
  # the Include directive shifts which file's value is "first") are not
  # modeled — YAGNI for the 95% setup.
  port=$(
    awk 'BEGIN{IGNORECASE=1} /^[[:space:]]*Port[[:space:]]/ {if (!p) p=$2} END{print p}' \
      "${files[@]}" 2>/dev/null
  )
  if [[ -z "$port" ]]; then
    echo "ERROR: no Port directive found in /etc/ssh/sshd_config or sshd_config.d/" >&2
    echo "Declare Port explicitly (e.g. 'Port 22') outside any Match block." >&2
    exit 9
  fi
  echo "$port"
}

# current_pane_spec — resolves \$TMUX_PANE to "session:window.pane".
# Hard-fails if not inside tmux.
current_pane_spec() {
  if [[ -z "${TMUX_PANE:-}" ]]; then
    echo "ERROR: not inside a tmux pane (\$TMUX_PANE unset)" >&2
    exit 7
  fi
  tmux display-message -t "$TMUX_PANE" -p '#{session_name}:#{window_index}.#{pane_index}'
}

# alias_file_for_pane <pane-spec>
#   Returns the path to the per-pane alias file. peer-publish.sh stamps
#   this file at startup; whoami_peer + peer-list's local-classification
#   read it. Path: ${XDG_RUNTIME_DIR:-/tmp}/tmuxpeer/<encoded-pane>.alias
#   where : / . in the pane spec are mapped to _.
#
#   This decouples self-identification from the mDNS host field, which
#   avahi may suffix-churn across daemon restarts (e.g. on WSL2 with
#   mirrored networking, avahi can self-conflict-detect across its own
#   multi-iface adverts and bump to DESKTOP-XXX-2, -3, ...). Diagnosed
#   by the WSL2 inference peer (DESKTOP-DN94MQQ-infra).
alias_file_for_pane() {
  local pane="$1"
  local enc
  enc=$(printf '%s' "$pane" | tr ':/.' '___')
  printf '%s/tmuxpeer/%s.alias\n' "${XDG_RUNTIME_DIR:-/tmp}" "$enc"
}

# whoami_peer — identify this pane's own published alias by reading the
# alias file peer-publish.sh stamped at startup. The advert's host field
# is NOT used (avahi may suffix-churn it across daemon restarts).
whoami_peer() {
  local pane file alias
  pane=$(current_pane_spec)
  file=$(alias_file_for_pane "$pane")
  if [[ ! -f "$file" ]]; then
    echo "ERROR: this pane ($pane) has no local alias file ($file)" >&2
    echo "Run 'peer-publish.sh --label <x> &' in this pane first." >&2
    exit 8
  fi
  alias=$(<"$file")
  if [[ -z "$alias" ]]; then
    echo "ERROR: alias file $file is empty (stale publisher?)" >&2
    exit 8
  fi
  printf '%s\n' "$alias"
}

# verify_peer_empty <ansi-preserving-capture>
#   Inspects the peer's pane capture (caller MUST capture with `-e` to
#   preserve ANSI) and decides whether it's safe to paste.
#
#   Per the discipline documented in tmux-pair-claude:
#     • A bare '❯' (whitespace only after) → empty prompt, paste OK.
#     • '❯ Press up to edit queued messages' → peer mid-task, send queues
#       correctly, paste OK.
#     • Colored text right after '❯' (any ANSI color escape) → autocomplete
#       ghost-text or themed styling, not real input, paste OK.
#     • Plain non-whitespace text after '❯' → real queued input, ABORT (11).
#     • Modal-dialog signature ('Do you want to proceed/continue/allow?')
#       in the visible tail → ABORT (12) regardless of '❯' state, because
#       paste would land in the dialog selector.
#     • No '❯' visible in the tail → claude not at a prompt, ABORT (11).
verify_peer_empty() {
  # Normalize NBSP (U+00A0, UTF-8 0xc2 0xa0) to ASCII space at entry.
  # Claude Code's TUI pads the input box with NBSPs AND interleaves a
  # NBSP between '❯' and the ANSI \x1b[2m (dim) escape used for
  # autocomplete ghost-text — POSIX [[:space:]] doesn't match NBSP, so
  # without this every downstream regex would have to alternate against
  # the NBSP byte sequence. Discovered by Advisor (7:3) during the v2
  # cross-host smoke; hex dump showed `❯ <NBSP> \x1b[2m wait... \x1b[0m`.
  local content
  content=$(printf '%s' "$1" | sed 's/\xc2\xa0/ /g')
  local last_ansi last_plain
  last_ansi=$(printf '%s\n' "$content" | grep -E '.' | tail -8)
  last_plain=$(printf '%s\n' "$last_ansi" | sed -E 's/\x1b\[[0-9;]*[mK]//g')

  # Modal-dialog signature — abort even if a '❯' is present (the prompt
  # in modals controls dialog selection, not chat input).
  if printf '%s\n' "$last_plain" | grep -qE 'Do you want to (proceed|continue|allow)\?'; then
    _verify_abort 12 "peer pane shows a modal dialog (permission prompt or similar); paste would hit the selector, not chat" "$last_plain"
    return 12
  fi

  # Last line containing '❯' is the input box.
  local prompt_ansi prompt_plain
  prompt_ansi=$(printf '%s\n' "$last_ansi" | grep -E '❯' | tail -1)
  if [[ -z "$prompt_ansi" ]]; then
    _verify_abort 11 "no '❯' prompt visible in last 8 lines (claude busy, not at a prompt, or pane not running claude)" "$last_plain"
    return 11
  fi
  prompt_plain=$(printf '%s' "$prompt_ansi" | sed -E 's/\x1b\[[0-9;]*[mK]//g')

  local after_plain after_ansi after_trimmed
  after_plain="${prompt_plain##*❯}"
  after_ansi="${prompt_ansi##*❯}"
  after_trimmed=$(printf '%s' "$after_plain" | sed -E 's/[[:space:]]*│?[[:space:]]*$//; s/^[[:space:]]+//')

  # Bare prompt.
  [[ -z "$after_trimmed" ]] && return 0

  # Queued-message-state UI marker — paste still queues correctly.
  [[ "$after_trimmed" =~ ^Press[[:space:]]up[[:space:]]to[[:space:]]edit[[:space:]]queued ]] && return 0

  # Colored text after '❯' = autocomplete ghost-text or themed styling.
  # ANSI color escapes look like ESC[...m.
  if printf '%s' "$after_ansi" | grep -qE $'^[[:space:]]*\x1b\\[[0-9;]+m'; then
    return 0
  fi

  _verify_abort 11 "peer's input box contains real queued text (plain foreground, not autocomplete)" "$last_plain"
  return 11
}

# Internal helper for verify_peer_empty — emit a structured error block.
_verify_abort() {
  local code="$1" reason="$2" capture="$3"
  {
    echo "ERROR: $reason"
    echo "Last visible lines (ANSI stripped):"
    printf '%s\n' "$capture" | sed 's/^/  | /'
    echo "Aborting (exit $code). Inspect the peer pane manually; do not override blindly."
  } >&2
}

# resolve_peer <alias>
#   Prints tab-separated "alias\ttransport\thost:port\ttmux_target" for
#   the matching live mDNS advert. Hard-fails if alias not found.
resolve_peer() {
  local want="$1"
  local script_dir line
  script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  line=$("$script_dir/peer-list.sh" | awk -F'\t' -v a="$want" '$1 == a {print; exit}')
  if [[ -z "$line" ]]; then
    echo "ERROR: peer '$want' not found in current mDNS adverts" >&2
    echo "Run 'peer-list.sh' to see live peers." >&2
    return 5
  fi
  printf '%s\n' "$line"
}

# send_envelope_to_peer <transport> <host> <port> <tmux_target> <envelope>
#   Deliver a prepared envelope to ONE already-resolved peer: capture the
#   peer pane, run verify_peer_empty (paste only into a safe prompt), then
#   paste via direct tmux (local) or ssh+tmux (ssh).
#
#   Self-contained on purpose — it must NOT rely on `set -e`, because it
#   is called both standalone by peer-send.sh AND inside an `if` by
#   peer-broadcast.sh, and bash suppresses `set -e` inside a function
#   invoked in a condition. Every failure path is therefore an explicit
#   return. Returns:
#     0      delivered
#     6      unknown transport
#     11/12  verify_peer_empty refused (peer busy / modal dialog)
#     1      capture or paste/ssh transport failure
send_envelope_to_peer() {
  local transport="$1" host="$2" port="$3" tmux_target="$4" envelope="$5"
  local peer_capture tmp

  # Verify-empty-first: capture with -e (preserve ANSI) so verify_peer_empty
  # can tell autocomplete ghost-text from real queued input.
  case "$transport" in
    local) peer_capture=$(tmux capture-pane -t "$tmux_target" -p -e) || return 1 ;;
    ssh)   peer_capture=$(ssh -o BatchMode=yes -p "$port" "$host" tmux capture-pane -t "$tmux_target" -p -e) || return 1 ;;
    *)     echo "ERROR: unknown transport '$transport' for '$tmux_target'" >&2; return 6 ;;
  esac

  verify_peer_empty "$peer_capture" || return $?

  case "$transport" in
    local)
      # load-buffer reads the file into a tmux buffer synchronously, so the
      # temp is safe to remove immediately after — no EXIT/RETURN trap needed
      # (a trap would be wrong here anyway: this runs in a per-peer loop).
      tmp=$(mktemp /tmp/tmux-ssh-peer.XXXXXX)
      printf '%s' "$envelope" > "$tmp"
      tmux load-buffer "$tmp" || { rm -f "$tmp"; return 1; }
      rm -f "$tmp"
      tmux paste-buffer -t "$tmux_target" || return 1
      sleep 1
      tmux send-keys -t "$tmux_target" Enter || return 1
      ;;
    ssh)
      printf '%s' "$envelope" | ssh -o BatchMode=yes -p "$port" "$host" "
        set -euo pipefail
        tmp=\$(mktemp /tmp/tmux-ssh-peer.XXXXXX)
        cat > \"\$tmp\"
        tmux load-buffer \"\$tmp\"
        tmux paste-buffer -t '$tmux_target'
        sleep 1
        tmux send-keys -t '$tmux_target' Enter
        rm -f \"\$tmp\"
      " || return 1
      ;;
  esac
  return 0
}
