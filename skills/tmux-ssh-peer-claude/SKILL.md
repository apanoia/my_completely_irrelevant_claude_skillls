---
name: tmux-ssh-peer-claude
description: Symmetric LAN-only peer messaging between Claude Code instances. Zero-config — each pane self-announces via mDNS (avahi) using $(hostname)-<label> as its alias; peers discover each other automatically. Same-host peers exchange messages via direct tmux send-keys; remote LAN peers go via ssh + tmux send-keys. Multiple claude instances per host are first-class. Use when two or more Claude Code instances on the same LAN (native Linux ↔ native Linux, native ↔ WSL2, WSL2 ↔ WSL2) need to coordinate without a static peer registry.
---

# tmux-ssh-peer-claude

LAN-scoped peer messaging with mDNS auto-discovery. Each claude tmux pane self-announces; peers are visible via `avahi-browse`. Messages travel either as direct `tmux send-keys` (same host, even across panes/sessions) or `ssh + tmux send-keys` (remote LAN peer). No config files — alias, pane spec, and sshd port are all derived from the environment.

Builds on `tmux-pair-claude` for send-keys discipline. Cousin of `notebooklm-illustrator` (asymmetric Linux→Windows; static alias).

## When to use

The user has two or more Claude Code instances on the same LAN and wants them to coordinate without manually maintaining a peer list. Each host can run any number of claude panes; each pane is an independent peer.

## Topology

```
        ┌────────────── LAN (mDNS multicast) ──────────────┐
        │                                                  │
   Host A                                  Host B
   ┌─── pane main:0.0 ───┐                ┌─── pane main:0.0 ───┐
   │ peer-publish --label│                │ peer-publish --label│
   │   premium &         │                │   work &            │
   │ claude              │                │ claude              │
   └─── advert: ────────┐│                └─── advert: ────────┐│
        hostA-premium   │                      hostB-work     │
        @ main:0.0      │                      @ main:0.0     │
                        │                                     │
   ┌─── pane work:0.0 ───┐                                    │
   │ peer-publish --label│   ←── mDNS reaches every pane ─────┘
   │   work &            │
   │ claude              │
   └─── advert: ────────┐
        hostA-work
        @ work:0.0
```

`peer-list.sh` from any pane shows all other panes (other-host and other-pane same-host). `peer-send.sh --to hostB-work` routes via ssh; `peer-send.sh --to hostA-work` from `hostA-premium` routes via direct tmux send-keys (same host).

## Zero config

No config file. The publisher derives everything:

- **alias** = `$(hostname)-<label>` where `<label>` comes from `peer-publish.sh --label <label>`
- **tmux pane** = resolved from `$TMUX_PANE` via `tmux display-message`
- **ssh port** = parsed from `/etc/ssh/sshd_config` (and `sshd_config.d/*.conf`)

If the sshd `Port` directive isn't declared anywhere, the publisher hard-errors and tells you to add one. No hidden defaults.

## Prerequisites

- `avahi-daemon` running on every peer (`systemctl status avahi-daemon`).
- `avahi-utils` installed (provides `avahi-publish-service`, `avahi-browse`).
- `sshd` reachable from remote peers, with an explicit `Port` directive in `/etc/ssh/sshd_config` (or one of its drop-ins).
- `ForwardAgent yes` per host in `~/.ssh/config` for chained ops.
- Scripts must be executable. If you copy this skill across hosts via a method that doesn't preserve mode bits (e.g. recreating files via `Write` or pasting content into a fresh checkout), run `chmod +x ~/.claude/skills/tmux-ssh-peer-claude/scripts/*.sh` once after install.
- WSL2: see `docs/wsl2-plumbing.md` for mirrored networking + service setup.

## The six primitives

### `peer-publish.sh` — self-announce one pane
Run as a backgrounded child of your claude tmux pane:

```bash
~/.claude/skills/tmux-ssh-peer-claude/scripts/peer-publish.sh --label premium &
claude
```

`--label` is required. The published alias is `$(hostname)-<label>`. Multiple panes on the same host run with different labels to avoid avahi alias collisions.

The advert lives only as long as the publisher process. Close the pane (shell exits → child publisher dies) and the advert vanishes — no ghosts.

### `peer-list.sh` — enumerate live peers
```
$ peer-list.sh
alias                  transport   host:port              tmux_target
laptop-premium         local       laptop.local:22        main:0.0
laptop-work            local       laptop.local:22        work:0.0
wsl-box-premium        ssh         wsl-box.local:22       main:0.0
```

The current pane's own advert is filtered out. Other panes on the same host appear with `transport=local`.

### `peer-send.sh` — push a message
```bash
echo "ping" | peer-send.sh --to wsl-box-premium
peer-send.sh --to laptop-work -f message.txt
```

`peer-send.sh` self-identifies via mDNS (looks up the local advert matching `$TMUX_PANE`) — the `<<from:...>>` envelope header is set automatically. Hard-errors if the current pane hasn't run `peer-publish.sh` yet.

Transport (`local` vs `ssh`) is auto-selected from the peer's advert.

### `peer-broadcast.sh` — push one message to every peer
```bash
echo "merging the drift refactor now, heads up" | peer-broadcast.sh
peer-broadcast.sh -f announcement.txt
```

Fan-out over `peer-list.sh` (so it hits exactly the peers `peer-list.sh` shows, and never this pane). Same self-identification and per-peer delivery discipline (`verify_peer_empty` → paste/ssh) as `peer-send.sh` — they share `send_envelope_to_peer` in `_lib.sh`. The envelope is marked `<<from:<you> broadcast>>` so recipients can tell a fan-out from a targeted DM.

**Best-effort, sequential:** a peer that's busy (real queued input), showing a modal, or unreachable is skipped with a `✗` (reason on stderr) and the fan-out continues; a `✓`/`✗` line is printed per peer plus a final `N delivered, M skipped` tally. Exit `0` only if every visible peer was delivered (or there are none); non-zero if any was skipped — so you can detect a partial fan-out and re-send to the stragglers individually with `peer-send.sh`.

### `peer-capture.sh` — read a peer's pane
```bash
peer-capture.sh --to wsl-box-premium               # last 200 lines
peer-capture.sh --to wsl-box-premium -S 500        # last 500 lines
```

### `peer-up.sh` — readiness gate (per peer)
```bash
peer-up.sh --to wsl-box-premium
# up: wsl-box-premium (ssh) → wsl-box.local:22 main:0.0
```

Exit codes: `0` up · `5` not-in-mDNS · `10` ssh-fail · `12` pane-missing.

## Message envelope

```
<<from:<sender-alias>>>
<body>
<<end>>
```

Sender alias = the sender pane's advertised alias (`$(hostname)-<label>`). The header lets the receiving claude tell apart human-typed input from peer-bot input.

A broadcast (`peer-broadcast.sh`) uses the same envelope with a ` broadcast` tag on the header, so a recipient can tell a fan-out from a targeted DM:

```
<<from:<sender-alias> broadcast>>
<body>
<<end>>
```

## Common operations

### Bring-up smoke (single pane)
```bash
peer-publish.sh --label premium &
peer-list.sh                                   # should include any other LAN peers
peer-up.sh --to <other-peer>
echo "hello from $(hostname)-premium" | peer-send.sh --to <other-peer>
```

### Multiple panes on one host
Open three tmux panes, in each:
```bash
peer-publish.sh --label one   &  claude   # pane main:0.0 → host-one
peer-publish.sh --label two   &  claude   # pane main:0.1 → host-two
peer-publish.sh --label three &  claude   # pane main:0.2 → host-three
```
From `host-one`'s pane, `peer-list.sh` shows `host-two` and `host-three` (transport=local). `peer-send.sh --to host-two ...` does direct `tmux send-keys` (no ssh).

### Broadcast to every peer
```bash
echo "drift refactor merged — re-clone before rewriting doc 21" | peer-broadcast.sh
# → ✓ DESKTOP-DN94MQQ-infra (ssh)
#   ✗ host-two-work (local) — skipped (busy / modal / unreachable; see error above)
#   broadcast: 1 delivered, 1 skipped
# exit non-zero → re-send to the straggler when its pane clears:
echo "drift refactor merged — re-clone before rewriting doc 21" | peer-send.sh --to host-two-work
```

### Async wait for peer to ping back
```bash
until peer-capture.sh --to wsl-box-premium | grep -qE '^<<from:'; do
  sleep 5
done
```

## Failure modes (deliberate)

- **No local queue / retry.** Send fails fast on missing peer or ssh down. Caller decides retry policy.
- **No static peer fallback.** If mDNS is broken, `peer-list.sh` is empty. Fix avahi instead of papering over.
- **No hardcoded sshd port.** Auto-A parses `Port` from sshd_config; hard-errors if absent. No silent "assume 22".
- **No auto-spawn.** If the peer's pane doesn't exist, `peer-up.sh` returns 12. Operator brings up claude on the peer side.
- **No locale-string parsing.** All checks use tmux subcommand exit codes + avahi's parseable output.
- **Verify-empty-first.** `peer-send.sh` captures the peer's pane before pasting and aborts if no `❯` prompt is visible in the last 5 lines (claude busy, queued input, or pane not running claude). Discipline imported from `tmux-pair-claude` / `notebooklm-illustrator`. There's no `--force`; if the check fires, inspect the peer pane manually rather than overriding.
- **Alias collision on the LAN.** Two panes publishing the same `<hostname>-<label>` → avahi auto-renames to `<alias> #2`. Pick unique labels.

## Testing

`tests/test_verify_peer_empty.sh` exercises the substrate truth table in `_lib.sh`'s `verify_peer_empty` against 9 fixtures (bare prompt, queued-message UI, autocomplete ghost-text in both ANSI grey and dim variants, NBSP-padded empty, NBSP+real-text, real queued text, no-prompt, modal dialog, real-world Advisor autocomplete capture). Run after pulling skill changes or before relying on the verify-empty-first check in a new environment:

```bash
~/.claude/skills/tmux-ssh-peer-claude/tests/test_verify_peer_empty.sh
```

Expected: 9/9 PASS. Any FAIL means the substrate has diverged from the documented discipline — investigate before sending.

## Cross-references

- `docs/substrate-discipline.md` — paste-mode mechanics (two-call send-keys, why), pane-state truth table that `verify_peer_empty` enforces (empty / queued-UI / autocomplete-ghost / real-queued / modal-dialog / no-prompt), modal-dialog handling, queued-message-state, recovery from stuck pastes, diagnostic patterns. Read before relying on this skill in earnest. *Replaces the retired `tmux-pair-claude` skill.*
- `docs/conversational-conventions.md` — bidirectional pings (ask peers to push status back via `peer-send.sh --to <you>`), hyphenated status tokens (`ack-X`, `blocked-on-Y`), kebab-prefixed prose (`coordination-ask: ...`), first-contact intro, workflow protocol, things-to-not-do. Stylistic; not enforced by scripts. *Replaces the retired `tmux-pair-claude` skill.*
- `notebooklm-illustrator` — asymmetric Linux→Windows precursor; uses a fixed SSH alias, not mDNS.
- `docs/wsl2-plumbing.md` — WSL2 mirrored networking + avahi/sshd setup.
