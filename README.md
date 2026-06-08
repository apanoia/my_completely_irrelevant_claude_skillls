# My Claude Skills

A collection of Claude skills for use in Claude Projects.

## Available Skills

| Skill | Description |
|-------|-------------|
| [github-cli](skills/github-cli/) | GitHub CLI (`gh`) wrapper for repos, branches, PRs, issues, releases |
| [github-deploy](skills/github-deploy/) | Deploy GitHub repos to remote servers via SSH with auto-detected build/start |
| [self-extracting-script](skills/self-extracting-script/) | Create self-extracting Bash scripts from any payload |
| [tmux-ssh-peer-claude](skills/tmux-ssh-peer-claude/) | Symmetric LAN peer messaging between Claude Code instances via mDNS auto-discovery + tmux send-keys (same-host bypasses ssh, remote LAN peers via ssh+tmux) |

## Installation

### Option 1: Download .skill file from Releases
1. Go to [Releases](../../releases)
2. Download the `.skill` file for the skill you want
3. Upload to your Claude Project

### Option 2: Manual installation
1. Clone this repository
2. Zip the skill folder (e.g., `zip -r github-cli.skill skills/github-cli`)
3. Upload the `.skill` file to your Claude Project

## Creating Releases

Tag a commit with the skill name and version:

```bash
git tag github-cli-v1.0.0
git push origin --tags
```

Or use the GitHub Actions workflow dispatch to manually create a release.

## License

MIT
