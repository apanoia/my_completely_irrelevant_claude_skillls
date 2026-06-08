# Conversational conventions

How to USE the messaging primitives effectively once they're working. Stylistic and protocol guidance — not enforced by any script, but consistently useful when two Claudes coordinate. Imported from the retired `tmux-pair-claude` skill.

The substrate (`peer-send.sh` / `peer-capture.sh` / etc.) is transport-agnostic; these conventions are about what to put INSIDE the envelope and how the receivers should reply.

## Bidirectional pings — don't poll, ask peers to push

Polling the other pane with `peer-capture.sh` works but is wasteful: you don't know when to look. The discipline is **ask the peer to send pings back to you** when they have news, instead of one side polling and the other silent.

The envelope's `<<from:<alias>>>` header already carries identity, so when peer A wants peer B to ping them back, A's first message says (roughly):

> When you have news, push a short ping with:
>
>     echo "<status>" | peer-send.sh --to <my-alias>
>
> I'll see it as a `<<from:<your-alias>>>` envelope in my pane.

Now both sides receive notifications when the other has news. The peer's pings arrive in your conversation as user messages, indistinguishable from real human input except short and conventionally hyphenated.

## Hyphenated status tokens

Conventionalize short pings as tokens, not sentences:

- `ack-<thing>` — acknowledgement (`ack-broadcast-event-pushed`).
- `<noun>-<verb>` — status (`registry-skeleton-pushed`, `tests-pending`, `gate-API-shipped`).
- `blocked-on-<thing>` — explicit blocker.

Compact updates with embedded version / commit info also work well as a single token-line:

- `apparmor-fragment-shipped-0.1.175-commit-98f391a-now-auditing-config_root-paths`
- `config_root-audit-done-0.1.176-2152838-only-real-migration-was-auto_steering`

Skim-readable, parseable, no need for the other side to send a paragraph when a token suffices.

## Prefix-tagged prose for medium-length asks

When the message is too rich for a token but doesn't justify pasting prose and asking the peer to `peer-capture.sh` it, use a **kebab-prefix + colon + prose** shape:

    coordination-ask: gates.list IPC handler is blocked on three public-side
    additions. Today _ExtensionContext exposes ws_server.register_message_handler
    so premium-defined verbs reach WS clients, but JaatoIPCServer._handle_message
    is a hardcoded isinstance chain — premium can't register handlers for IPC
    clients ...

    shape-confirmed-going-with-A: landing the three additions exactly as you
    proposed, mirrors the WS register_message_handler shape, defers any router
    unification to a follow-up. ...

The prefix telegraphs the message's intent (`coordination-ask:`, `shape-confirmed-going-with-A:`, `apparmor-fragment-contract:`) so the receiving claude can route it to the right mental context immediately. Include all the actionable detail in the prose — receiver shouldn't have to capture-pane afterwards.

Long content (design discussions, code recaps, decision rationale) still stays in the originating pane. The receiving side reads it via `peer-capture.sh --to <alias> -S <lines>`.

## Workflow protocol

1. **First contact.** Establish the pattern explicitly:

       echo "<intro paragraph: who I am, what we're doing, the work split, any open questions, the request that you ping me back via peer-send.sh --to <my-alias>>" \
         | peer-send.sh --to <peer-alias>

   Include in the intro: your alias (so the peer can ping you back), the request that they push pings to your pane, the convention for short tokens.

2. **During collaboration.**
   - Outbound short pings: one-line `echo "<token>" | peer-send.sh --to <peer>` — the substrate handles the two-call discipline.
   - Outbound long messages: `peer-send.sh --to <peer> -f <file>` or heredoc into stdin.
   - Inbound short pings arrive in your conversation as envelopes; respond inline.
   - Inbound long content: `peer-capture.sh --to <peer> -S <lines>` to read.

3. **Closing the loop.** When done, tell them the work is shipped (commit sha, branch name, any caveats) so they can pull and verify. A final `ack-shipped-<sha>` from each side seals it.

## Things to NOT do

- **Do not commit to architecture decisions in tmux without checking with the user.** The user is participating in the collaboration too — technical decisions made between two Claudes can leave the user out of the loop. Use descriptive language ("here are the trade-offs") rather than prescriptive ("X is right") on substantive choices.

- **Do not flood the peer with status spam.** A ping per meaningful state change is right; a ping per file edit is too much.

- **Do not assume the peer is using the same conventions.** Establish the protocol explicitly in the first message — short tokens, bidirectional pings, two-call submit pattern (the substrate handles the last, but they may be on a different skill version).

- **Do not retry into a queued-message state.** If your last `peer-send.sh` succeeded against `❯ Press up to edit queued messages`, the peer has your message. Retrying stacks queued messages and clutters their next turn.

## When in doubt

If you are not sure whether your message landed, send a short `status-check-did-you-receive` ping and wait. Do not retry with a new wall of text — that just clogs their input queue if the first one also landed.

If the receiver is silent for an unusually long time and you're certain your send went through (`peer-send.sh` returned 0), `peer-capture.sh --to <peer>` to see what they're actually showing — might be deep in a tool-use, might be on a modal dialog, might have crashed.
