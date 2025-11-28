# My Claude Skills

A collection of Claude skills for use in Claude Projects.

## Available Skills

| Skill | Description |
|-------|-------------|
| [github-repo-init](skills/github-repo-init/) | Initialize empty GitHub repos with an initial commit |
| [github-push](skills/github-push/) | Push files to GitHub repositories using REST API (no git required) |
| [self-extracting-script](skills/self-extracting-script/) | Create self-extracting Bash scripts from any payload |

### Workflow for New Repos

```
1. github-repo-init  →  Initialize empty repo with first commit
2. github-push       →  Push additional files (now works!)
```

## Installation

### Option 1: Download .skill file from Releases
1. Go to [Releases](../../releases)
2. Download the `.skill` file for the skill you want
3. Upload to your Claude Project

### Option 2: Manual installation
1. Clone this repository
2. Zip the skill folder (e.g., `zip -r github-push.skill skills/github-push`)
3. Upload the `.skill` file to your Claude Project

## Creating Releases

Tag a commit with the skill name and version:

```bash
git tag github-push-v1.0.0
git push origin --tags
```

Or use the GitHub Actions workflow dispatch to manually create a release.

## License

MIT
