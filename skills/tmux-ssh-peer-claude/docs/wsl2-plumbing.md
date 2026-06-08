# WSL2 plumbing for tmux-ssh-peer-claude

WSL2 needs **sshd** + **avahi-daemon** + **mDNS reachable from the LAN**. The cleanest path is mirrored networking; without it mDNS is awkward because WSL2's NAT keeps adverts inside the private subnet.

## Mirrored networking (Windows 11 22H2+) — required

Edit `%USERPROFILE%\.wslconfig`:

```ini
[wsl2]
networkingMode=mirrored
```

Restart WSL: `wsl --shutdown`, then re-open the distro.

With mirrored mode the WSL2 distro shares the Windows host's network interfaces — mDNS adverts go straight onto the LAN, and peers can SSH to the distro at its mDNS name.

If you can't enable mirrored mode (older Windows, policy restriction, etc.), this skill won't work cleanly. Static config is out of scope — see the design discussion for that.

## Port collision: the Windows host may already own :22

With mirrored networking the distro shares the Windows host's network
stack, so any port the **Windows** side is already listening on is
unavailable inside WSL. The common offender is the Windows OpenSSH
Server, which binds `:22` — WSL's `ssh.socket` then fails to bind
`0.0.0.0:22` with `Address already in use`, and the `openssh-server`
package post-install dies half-configured (dpkg state `iF`,
`deb-systemd-invoke` errors).

Detect it before installing — probe `:22` and read the banner:

```bash
# A Windows-side sshd answers with "_for_Windows".
timeout 3 bash -c 'exec 3<>/dev/tcp/127.0.0.1/22; head -c 40 <&3'
# SSH-2.0-OpenSSH_for_Windows_9.5   <- collision: Windows owns :22
```

(In mirrored mode the WSL loopback can black-hole non-listening ports,
so probe the host's LAN IP if `127.0.0.1` hangs.)

Fix: put WSL's sshd on an alternate port (e.g. **2222**). The skill
reads whatever the `Port` directive says, so an alt port is fully
supported — nothing else changes.

```bash
# 1. Tell sshd to listen on 2222 (a drop-in keeps the stock config clean).
printf 'Port 2222\n' | sudo tee /etc/ssh/sshd_config.d/wsl-peer.conf

# 2. Override ssh.socket to match. A bare `ListenStream=2222` bound
#    IPv6-ONLY on at least one setup (IPv4 LAN connects then refused) —
#    clear the inherited :22 and list BOTH families explicitly.
sudo mkdir -p /etc/systemd/system/ssh.socket.d
sudo tee /etc/systemd/system/ssh.socket.d/override.conf >/dev/null <<'EOF'
[Socket]
ListenStream=
ListenStream=0.0.0.0:2222
ListenStream=[::]:2222
EOF

sudo systemctl daemon-reload
sudo systemctl reset-failed ssh.socket   # clear the prior bind failure
sudo dpkg --configure -a                 # finish the half-configured package
sudo systemctl enable --now ssh.socket
```

Verify both families are bound: `ss -tlnp | grep :2222` should show
`0.0.0.0:2222` **and** `[::]:2222`.

## Inside the WSL2 distro

```bash
sudo apt update
sudo apt install -y openssh-server avahi-daemon avahi-utils

# Enable + start sshd.
sudo systemctl enable ssh
sudo systemctl start  ssh

# Enable + start avahi-daemon (publishes mDNS, lets peers see this host).
sudo systemctl enable avahi-daemon
sudo systemctl start  avahi-daemon

# Sanity checks (run inside the distro).
ss -tlnp | grep :22                # sshd listening (use your Port if alt, e.g. :2222)
avahi-browse -ta | grep tmuxpeer   # adverts visible after peer-publish.sh starts
```

> If you moved sshd off `:22` (see "Port collision" above), enable
> `ssh.socket` rather than `ssh.service` so the socket override takes
> effect, and grep your actual port.

If the WSL2 distro doesn't use systemd, enable systemd via `/etc/wsl.conf`:

```ini
[boot]
systemd=true
```

Then `wsl --shutdown` and re-enter.

## Windows firewall — inbound to WSL (mirrored mode)

Mirrored networking shares the host stack, so **the Windows firewall
governs inbound traffic to WSL services**. A freshly chosen port is
unreachable from the LAN until it's allowed there — and the failure is
distinctive: a LAN TCP connect **hangs / times out (dropped)** rather
than being **refused**. ("Refused" = sshd isn't listening; "hangs" = a
firewall is dropping the SYN.)

Two layers must allow it. Run in an **elevated** PowerShell on Windows:

```powershell
# 1. Windows Defender firewall (the host's own inbound).
New-NetFirewallRule -DisplayName "WSL2 SSH 2222" -Direction Inbound `
  -Action Allow -Protocol TCP -LocalPort 2222 -Profile Any

# 2. Hyper-V firewall — mirrored mode routes WSL inbound through this.
New-NetFirewallHyperVRule -Name "WSL-SSH-2222" -DisplayName "WSL SSH 2222" `
  -Direction Inbound -VMCreatorId '{40E0AC32-46A5-438A-A0B2-2B479E8F2E90}' `
  -Protocol TCP -LocalPorts 2222 -Action Allow
```

`{40E0AC32-46A5-438A-A0B2-2B479E8F2E90}` is the well-known WSL
VM-creator GUID. Querying rules (`Get-NetFirewall*`) also needs
elevation — `Access denied (Error 5)` from a normal shell just means
"run as admin", not that the rule is missing. Repeat for any other
LAN-facing WSL port (mDNS is UDP 5353; plus your app ports).

## avahi host-name churn (multi-interface self-conflict)

On WSL2 with mirrored networking the distro has several interfaces
(`eth0`, `eth1`, `docker0`, `lo`), and avahi announces the host name on
**all** of them. Across daemon restarts avahi's conflict detector can
trip on its own lingering/reflected record and bump the name —
`DESKTOP-X` -> `DESKTOP-X-2` -> `-3` ... (journal: `Host name conflict,
retrying with DESKTOP-X-2 ... Server startup complete. Host name is
DESKTOP-X-2.local`). Nothing live holds the plain name
(`avahi-resolve-host-name <name>.local` times out), so it's a
self-conflict, not a real peer.

Why it matters: the kernel `hostname` stays put, but every service
advert's **host field** now carries the bumped name. The skill's self-id
is robust to this (it reads a per-pane alias file, not the advert host),
but anything keying off the advert host vs `hostname` will mismatch.

Durable fix - pin a stable name on the LAN interface only:

```bash
sudo tee /etc/avahi/avahi-daemon.conf >/dev/null <<EOF
[server]
host-name=DESKTOP-X            # your stable name, == `hostname`
allow-interfaces=eth1          # LAN iface only - stops multi-iface self-conflict
use-ipv4=yes
use-ipv6=yes

[publish]
publish-addresses=yes
EOF
sudo systemctl restart avahi-daemon
avahi-resolve-host-name -4 DESKTOP-X.local   # should resolve to your LAN IP
```

## SSH config on peer hosts

Once mirrored networking is on, the WSL2 distro publishes itself under a mDNS name (usually `<distro-hostname>.local`).

```ssh-config
Host dani-wsl
    HostName dani-wsl.local
    ForwardAgent yes
    IdentityFile ~/.ssh/id_ed25519
```

`ForwardAgent yes` lets chained ops on the peer use your local agent's keys without re-prompting.

## Sanity check

From any LAN peer:

```bash
ssh -o BatchMode=yes dani-wsl true && echo "WSL2 sshd reachable"
avahi-browse -tprk _tmuxpeer._tcp | grep dani-wsl && echo "WSL2 advert visible"
```

If either fails, fix that layer before touching the skill scripts.
