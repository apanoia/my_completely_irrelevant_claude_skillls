---
name: github-push
description: Push files to GitHub repositories using the REST API via Python or curl/bash. Use when Claude needs to commit and push files to GitHub without git CLI, upload code or content to repositories, or automate GitHub file updates via API.
---

# GitHub Push Skill

Push files to GitHub repositories using the GitHub REST API. No git installation required.

## Quick Start

### Python (recommended for multiple files)

```bash
python scripts/github_push.py --token TOKEN --repo owner/repo --file local.py --dest path/in/repo.py
```

### Bash/curl (lightweight single file)

```bash
bash scripts/github_push.sh -t TOKEN -r owner/repo -f local.py -d path/in/repo.py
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

A GitHub Personal Access Token (PAT) is required. Token can be passed via `--token`/`-t` flag or `GITHUB_TOKEN` environment variable.

### Fine-grained PAT (recommended)

Create at: https://github.com/settings/tokens?type=beta

| Permission | Level | Required |
|------------|-------|----------|
| Contents | Read and write | ✓ |
| Metadata | Read | Auto-granted |
| Workflows | Read and write | Only for `.github/workflows/*` |

Setup:
1. GitHub → Settings → Developer Settings → Fine-grained tokens
2. Select "Only select repositories" → choose target repo(s)
3. Permissions → Repository permissions → **Contents: Read and write**
4. If pushing GitHub Actions workflows: also enable **Workflows: Read and write**
5. Generate token

> **Note:** Pushing files to `.github/workflows/` requires the Workflows permission. Without it, you'll get a 403 error even if Contents permission is granted.

### Classic PAT (alternative)

Create at: https://github.com/settings/tokens → "Generate new token (classic)"

| Scope | Use case |
|-------|----------|
| `repo` | Full access (includes workflows) |
| `public_repo` | Public repos only |
| `workflow` | Required if using fine-grained scopes and pushing workflows |

## Python Script Usage

### Single file

```bash
python scripts/github_push.py \
    --token ghp_xxxx \
    --repo myuser/myrepo \
    --file README.md \
    --dest docs/README.md \
    --branch main \
    --message "Update readme"
```

### Multiple files (single commit)

```bash
python scripts/github_push.py \
    --token ghp_xxxx \
    --repo myuser/myrepo \
    --files src/main.py:main.py tests/test.py:tests/test.py \
    --message "Add source and tests"
```

Format: `local_path:dest_path` (if same, just `filename`)

## Curl/Bash Script Usage

```bash
# Set token as env var (optional)
export GITHUB_TOKEN=ghp_xxxx

# Push file
bash scripts/github_push.sh -r owner/repo -f script.py -d src/script.py -m "Add script"
```

Options: `-t` token, `-r` repo, `-f` file, `-d` dest, `-b` branch, `-m` message

## Inline curl (no script)

For quick one-off pushes:

```bash
# Encode content
CONTENT=$(base64 -w 0 myfile.txt)

# Push (create new file)
curl -X PUT \
  -H "Authorization: token $GITHUB_TOKEN" \
  -H "Accept: application/vnd.github+json" \
  -d "{\"message\":\"Add file\",\"content\":\"$CONTENT\",\"branch\":\"main\"}" \
  "https://api.github.com/repos/owner/repo/contents/path/to/file.txt"
```

To update existing file, add `"sha":"<file_sha>"` to payload (get SHA from GET request first).

## Error Handling

| Error | Cause | Fix |
|-------|-------|-----|
| 401 Bad credentials | Invalid token | Regenerate PAT |
| 404 Not Found | Repo doesn't exist or no access | Check repo name and token permissions |
| 409 Conflict | SHA mismatch on update | Fetch latest SHA first |
| 422 Validation failed | Branch doesn't exist | Create branch or use correct name |

## Notes

- Creates file if it doesn't exist, updates if it does (Python script handles SHA automatically)
- Binary files are supported (base64 encoded)
- For large batches (>20 files), consider chunking to avoid rate limits
