---
name: github-repo-init
description: Initialize empty GitHub repositories with an initial commit. Use before github-push when working with newly created repos that have no commits. Can also create new repositories.
---

# GitHub Repo Init Skill

Initialize empty GitHub repositories with an initial commit, enabling subsequent use of github-push. Can also create new repositories.

## Quick Start

```bash
# Initialize an empty repo with a README
python scripts/github_repo_init.py --token TOKEN --repo owner/repo

# Initialize with custom files
python scripts/github_repo_init.py --token TOKEN --repo owner/repo \
    --readme "# My Project" --license MIT --gitignore Python

# Create a new repo and initialize it
python scripts/github_repo_init.py --token TOKEN --repo owner/new-repo --create
```

## Why This Skill?

Empty GitHub repositories have no commits, branches, or refs. The `github-push` skill's batch mode requires an existing commit to work. This skill bridges that gap by:

1. Creating the initial commit structure
2. Setting up the default branch
3. Optionally adding standard files (README, LICENSE, .gitignore)

**Workflow:**
```
Empty repo → github-repo-init → github-push (now works!)
```

## Requirements

### Claude.ai Network Allowlist

When using this skill in Claude.ai Projects, you must whitelist `api.github.com` in your project's network settings:

1. Go to your Claude Project settings
2. Find **Network/Egress settings**
3. Add `api.github.com` to the allowed domains
4. **Start a new chat** (network settings load at conversation start)

> **Note:** The domain `github.com` (without `api.`) is not sufficient - the REST API uses `api.github.com`.

### GitHub Personal Access Token

A GitHub Personal Access Token (PAT) is required.

### Fine-grained PAT

| Permission | Level | Required |
|------------|-------|----------|
| Contents | Read and write | ✓ |
| Metadata | Read | Auto-granted |
| Administration | Read and write | Only if using `--create` |

### Classic PAT

| Scope | Use case |
|-------|----------|
| `repo` | Full access (recommended) |
| `public_repo` | Public repos only |

## Usage

```bash
python scripts/github_repo_init.py --token TOKEN --repo owner/repo [options]
```

### Options

| Option | Description |
|--------|-------------|
| `--token`, `-t` | GitHub PAT (or use `GITHUB_TOKEN` env var) |
| `--repo`, `-r` | Repository in `owner/repo` format |
| `--branch`, `-b` | Default branch name (default: `main`) |
| `--readme` | README.md content (default: `# {repo-name}`) |
| `--license` | License type: `MIT`, `Apache-2.0`, `GPL-3.0`, etc. |
| `--gitignore` | .gitignore template: `Python`, `Node`, `Go`, etc. |
| `--create` | Create the repository if it doesn't exist |
| `--private` | Make new repo private (only with `--create`) |
| `--description` | Repository description (only with `--create`) |
| `--message`, `-m` | Initial commit message |

## Examples

### Basic initialization
```bash
python scripts/github_repo_init.py -t ghp_xxxx -r myuser/myrepo
```

### With LICENSE and .gitignore
```bash
python scripts/github_repo_init.py -t ghp_xxxx -r myuser/myrepo \
    --license MIT \
    --gitignore Python \
    --readme "# My Python Project\n\nA cool project."
```

### Create new private repo and initialize
```bash
python scripts/github_repo_init.py -t ghp_xxxx -r myuser/new-project \
    --create --private \
    --description "My new project" \
    --license MIT
```

## Available Templates

### License types
`MIT`, `Apache-2.0`, `GPL-3.0`, `GPL-2.0`, `BSD-2-Clause`, `BSD-3-Clause`, `LGPL-2.1`, `MPL-2.0`, `AGPL-3.0`, `Unlicense`, `CC0-1.0`

### .gitignore templates
`Python`, `Node`, `Go`, `Java`, `Rust`, `C`, `C++`, `Ruby`, `Swift`, `Kotlin`, `Scala`, `R`, `Julia`, `Haskell`, `Elixir`, `Terraform`, `VisualStudio`, `JetBrains`, `macOS`, `Windows`, `Linux`

## Error Handling

| Error | Cause | Fix |
|-------|-------|-----|
| 401 Bad credentials | Invalid token | Regenerate PAT |
| 403 Forbidden | Insufficient permissions | Add required permissions |
| 404 Not Found | Repo doesn't exist | Use `--create` or create manually |
| 422 Already initialized | Repo has commits | Use github-push directly |

## Notes

- Idempotent for empty repos - safe to run multiple times
- Fails gracefully if repo already has commits (use github-push instead)
- LICENSE and .gitignore templates are fetched from GitHub's API
