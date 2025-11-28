# GitHub CLI Quick Reference

## One-liners

### Push file to repo (no git clone needed)
```bash
gh api -X PUT repos/OWNER/REPO/contents/PATH \
    -f message="MSG" \
    -f content="$(base64 -w0 FILE)" \
    -f branch="main"
```

### Create branch
```bash
gh api -X POST repos/OWNER/REPO/git/refs \
    -f ref="refs/heads/BRANCH" \
    -f sha="$(gh api repos/OWNER/REPO/git/refs/heads/main --jq '.object.sha')"
```

### Create PR via API
```bash
gh api -X POST repos/OWNER/REPO/pulls \
    -f title="TITLE" \
    -f head="BRANCH" \
    -f base="main"
```

### Delete branch
```bash
gh api -X DELETE repos/OWNER/REPO/git/refs/heads/BRANCH
```

### Get file content
```bash
gh api repos/OWNER/REPO/contents/PATH --jq '.content' | base64 -d
```

### List repo tree
```bash
gh api repos/OWNER/REPO/git/trees/main?recursive=1 --jq '.tree[].path'
```

## Patterns for Claude

### Push multiple files (loop)
```bash
for file in file1.py file2.py; do
    dest="src/$file"
    sha=$(gh api "repos/OWNER/REPO/contents/$dest" --jq '.sha' 2>/dev/null || echo "")
    
    if [ -n "$sha" ]; then
        gh api -X PUT "repos/OWNER/REPO/contents/$dest" \
            -f message="Update $dest" \
            -f content="$(base64 -w0 "$file")" \
            -f sha="$sha" \
            -f branch="main"
    else
        gh api -X PUT "repos/OWNER/REPO/contents/$dest" \
            -f message="Add $dest" \
            -f content="$(base64 -w0 "$file")" \
            -f branch="main"
    fi
done
```

### Create PR workflow (branch + files + PR)
```bash
REPO="owner/repo"
BRANCH="feature/my-change"
BASE="main"

# 1. Create branch
gh api -X POST "repos/$REPO/git/refs" \
    -f ref="refs/heads/$BRANCH" \
    -f sha="$(gh api repos/$REPO/git/refs/heads/$BASE --jq '.object.sha')"

# 2. Push files to branch
gh api -X PUT "repos/$REPO/contents/src/main.py" \
    -f message="Add main.py" \
    -f content="$(base64 -w0 main.py)" \
    -f branch="$BRANCH"

# 3. Create PR
gh api -X POST "repos/$REPO/pulls" \
    -f title="Add main module" \
    -f body="This PR adds the main module" \
    -f head="$BRANCH" \
    -f base="$BASE"
```

### Initialize empty repo
```bash
REPO="owner/repo"
gh api -X PUT "repos/$REPO/contents/README.md" \
    -f message="Initial commit" \
    -f content="$(echo '# My Repo' | base64 -w0)" \
    -f branch="main"
```
