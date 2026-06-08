#!/usr/bin/env bash
# Substrate test fixture for verify_peer_empty in _lib.sh.
# Covers the pane-state truth table from docs/substrate-discipline.md:
#   bare prompt, queued-message UI marker, autocomplete ghost-text
#   (ANSI grey AND ANSI dim variants), NBSP padding, NBSP + real text,
#   real queued text, no prompt visible, modal dialog.
#
# Run from anywhere; SCRIPT_DIR resolves the sibling scripts/ dir
# relative to this file so the fixture is portable across hosts.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../scripts" && pwd)"
source "$SCRIPT_DIR/_lib.sh"

run_test() {
  local name="$1" expected="$2" content="$3"
  local actual
  set +e
  ( verify_peer_empty "$content" >/dev/null 2>&1 )
  actual=$?
  set -e
  local pass="PASS"
  [[ "$actual" -ne "$expected" ]] && pass="FAIL"
  printf '%-50s expected=%d got=%d  %s\n' "$name" "$expected" "$actual" "$pass"
}

run_test "bare prompt (empty)"        0  $'header\n│ ❯                              │'
run_test "queued-msg state"           0  $'header\n│ ❯ Press up to edit queued messages │'
run_test "real queued text"           11 $'header\n│ ❯ hello typing                │'
run_test "no prompt at all"           11 $'just a bash shell\n$ ls -la\nfile.txt'
run_test "modal dialog"               12 $'│ Do you want to proceed?    │\n│ 1. Yes                     │\n│ ❯ 1. Yes                  │'

# Autocomplete ghost-text: '❯' followed by ANSI grey escape + text.
GHOST=$'header\n│ ❯ \x1b[38;5;240mship A\x1b[0m              │'
run_test "autocomplete ghost-text"    0  "$GHOST"

# NBSP-padded empty prompt — what Claude Code TUI actually renders.
# 0xc2 0xa0 is U+00A0 (non-breaking space). [[:space:]] does NOT match it.
NBSP_PAD=$'header\n│ ❯\xc2\xa0\xc2\xa0\xc2\xa0\xc2\xa0\xc2\xa0\xc2\xa0\xc2\xa0\xc2\xa0 │'
run_test "NBSP-padded empty prompt"   0  "$NBSP_PAD"

# NBSP between '❯' and real queued text — should still abort (NBSP normalizes
# to space, then "real text" after the space is non-whitespace).
NBSP_PLUS_TEXT=$'header\n│ ❯\xc2\xa0hello typing │'
run_test "NBSP + real text → ABORT"   11 "$NBSP_PLUS_TEXT"

# Real-world autocomplete from Advisor (7:3) pane — exact byte sequence
# captured by xxd: '❯' + NBSP + \x1b[2m + text + \x1b[0m. The NBSP must
# be normalized so the ANSI-check regex sees '[[:space:]]*\x1b[2m' and
# treats this as ghost-text. Diagnosed by Advisor + vLLM peer during the
# v2 cross-host smoke.
REAL_GHOST=$'header\n\x1b[39m❯\xc2\xa0\x1b[2mwait for premium response\x1b[0m'
run_test "real-world advisor autocomplete"  0  "$REAL_GHOST"
