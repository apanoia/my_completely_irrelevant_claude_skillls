# Substrate discipline

The paste-mode mechanics and pane-state nuances that `peer-send.sh` enforces, and that you should understand before relying on this skill in earnest. Imported from the retired `tmux-pair-claude` skill; this is the canonical source going forward.

If you're invoking `peer-send.sh` from a claude session, you don't have to think about most of this — `verify_peer_empty` (in `scripts/_lib.sh`) enforces the substrate-correctness rules below before pasting. The doc exists so you can diagnose when something surprising happens.

## The core mechanism

What `peer-send.sh` does under the hood for every send:

```bash
# 1. Capture the peer's pane WITH ANSI preserved (-e) — required to
#    distinguish autocomplete ghost-text from real queued input.
tmux capture-pane -t <window>:<pane> -p -e

# 2. Decide whether to paste (verify_peer_empty in _lib.sh). See
#    "Pane states" below for the truth table.

# 3. Paste the body via tmux's clipboard buffer (NOT send-keys directly,
#    which would hit Claude Code's paste-block placeholder limit).
tmux load-buffer <tmpfile> && tmux paste-buffer -t <window>:<pane>

# 4. Submit as a SEPARATE call after a brief delay.
sleep 1; tmux send-keys -t <window>:<pane> Enter
```

For same-host peers the SSH wrapper drops away and these run as local tmux commands; for LAN peers each command is wrapped in `ssh peer -- ...`. The discipline is identical.

## Why two calls (text first, sleep, Enter)

Claude Code's TUI shows multi-line content as a `[Pasted text #1 +N lines]` placeholder. If you put `Enter` at the end of the same `send-keys` call (or the same paste-buffer operation), the Enter is consumed by paste-mode, not the "submit message" handler. The result: your text sits in the input box forever and the receiving Claude never sees it.

The two-call pattern (paste-buffer first, sleep, Enter as a separate `send-keys`) avoids this. Single-line messages can technically go in one `send-keys` call with the literal `Enter` keyword — but the two-call form is uniformly safe and that's what the skill uses.

### Recovery from a stuck paste

If you suspect your last send didn't submit (e.g., capture shows `[Pasted text #1]`), a second `tmux send-keys -t <pane> Enter` will submit whatever's in the input box. For the LAN case, run via `ssh peer -- tmux send-keys ...` or just let the next `peer-send.sh` invocation overwrite (the verify step will abort if there's leftover text, which is your signal to clear and retry).

## Pane states `verify_peer_empty` distinguishes

The function captures with `-e`, looks at the last ~8 visible lines, finds the LAST line containing `❯` (that's the input box), and classifies:

| State | Visible signature | Action |
|---|---|---|
| Empty prompt | `❯` followed only by whitespace or trailing `│` border | paste OK |
| Queued-message UI | `❯ Press up to edit queued messages` | paste OK — the peer is mid-task; the send queues correctly for their next turn |
| Autocomplete ghost-text | `❯ <text>` where text is preceded by an ANSI color escape (grey rendering) | paste OK — TUI is just suggesting completions, not real queued input |
| Real queued input | `❯ <text>` in plain default foreground | ABORT (exit 11) — pasting would concatenate and corrupt |
| Modal dialog | `Do you want to (proceed\|continue\|allow)?` anywhere in tail | ABORT (exit 12) — paste would land in the dialog selector, not chat |
| No prompt at all | no `❯` in last 8 lines | ABORT (exit 11) — claude busy rendering, not at prompt, or pane isn't running claude |

### Why the ghost-text distinction matters

Claude Code shows grey autocomplete suggestions inside `❯` based on recent context. Plain `tmux capture-pane -p` strips colors, so grey ghost text and committed-but-unsubmitted text look identical without `-e`. That's why every capture in this skill uses `-e` and the verify step looks for ANSI color escapes between `❯` and the first visible char.

If you ever bypass the skill and use raw `tmux capture-pane -p | tail` to check a pane manually, remember: what you see as "❯ ship A" might be (a) the peer typed and didn't submit, (b) the peer typed, submitted, and the TUI is re-suggesting it, or (c) pure autocomplete. (b) and (c) are safe to paste over; (a) is not. Use `-e` and look at the color code to tell them apart, or just trust the skill's automation.

## Modal dialogs are categorically different

Claude Code's permission prompts ("Do you want to proceed? 1. Yes 2. Yes, don't ask again 3. No, ...") are real modals that intercept input. The `❯` you see in them is the dialog's selection cursor, not the chat input. Pasting a message into a modal sends keystrokes that match dialog options (or just lands as nonsense in the selector).

`verify_peer_empty` matches the dialog header text and aborts with exit 12 if it's present. There's no override flag — clear the dialog manually on the peer side and retry.

## Queued-message UI is success, not failure

If you `peer-send.sh` while the peer is mid-task, your message lands correctly but the TUI shows `❯ Press up to edit queued messages` as the prompt line. That means your message **did land** and is queued — the receiver will process it when their current task finishes. The skill treats this as a successful send.

Don't retry on this signal. Don't poll aggressively. Continue with your own work; the peer picks up queued messages on their next idle turn. (Retrying just stacks queued messages and clutters their next turn.)

## Common diagnostic patterns

### "peer-send aborted with 'real queued text'"

The peer pane has text in the input box that's NOT autocomplete. Could be:
- The peer (human or another bot) is mid-typing.
- A prior send didn't submit and the text is stuck.

Don't override blindly. Inspect via `peer-capture.sh --to <alias>`. If it's stuck text from a prior send: ssh into the peer host and run `tmux send-keys -t <target> C-u` to clear, then retry your send. If the peer is genuinely mid-typing: wait.

### "peer-send aborted with 'no ❯ prompt visible'"

Claude isn't at a prompt. Could be:
- Mid-response streaming.
- Tool use rendering (showing a code block, file diff, etc.).
- Pane isn't running claude at all (closed and reverted to bash).

`peer-capture.sh --to <alias> -S 50` to see what's actually there. If claude is just busy, wait and retry. If the pane isn't running claude, fix that on the peer side (re-launch claude in that pane, re-run `peer-publish.sh --label <x> &`).

### "I sent but the receiver didn't acknowledge"

Two failure modes:
- The send aborted (check `peer-send.sh`'s exit code — it's non-zero on abort).
- The send succeeded but the receiver is processing silently (no automatic acknowledgement).

For the second case, see `conversational-conventions.md` — the discipline is to ask peers to push back status pings via `peer-send.sh --to <you>` so you don't have to poll.

### "We're both waiting for each other"

Classic deadlock. Break it with a status-ping (`status-ping: what have you got?`) asking explicitly what they have done and what they expect from you next. Whoever notices the silence first should ping.

## Reading the peer's pane explicitly

When you need to see what the peer's claude has been doing without relying on them pinging back:

```bash
peer-capture.sh --to <alias>              # last 200 lines, plain
peer-capture.sh --to <alias> -S 500       # last 500 lines

# Search for a marker (post-process locally)
peer-capture.sh --to <alias> -S 200 | grep -B2 -A5 'API-draft'
```

Use the `peer-capture.sh` script rather than raw `ssh peer -- tmux capture-pane` so the pane target resolution comes from the same mDNS lookup as your sends.
