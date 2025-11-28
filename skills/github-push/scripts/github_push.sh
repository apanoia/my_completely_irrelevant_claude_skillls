#!/bin/bash
# Push a file to GitHub using curl and the GitHub REST API
# Usage: ./github_push.sh -t TOKEN -r owner/repo -f local_file [-d dest_path] [-b branch] [-m "message"]

set -e

# Defaults
BRANCH="main"
MESSAGE="Update via github-push skill"
DEST=""

usage() {
    cat << EOF
Usage: $0 -t TOKEN -r REPO -f FILE [-d DEST] [-b BRANCH] [-m MESSAGE]

Options:
    -t TOKEN    GitHub personal access token (or set GITHUB_TOKEN env var)
    -r REPO     Repository in 'owner/repo' format
    -f FILE     Local file to push
    -d DEST     Destination path in repo (default: same as filename)
    -b BRANCH   Target branch (default: main)
    -m MESSAGE  Commit message

Example:
    $0 -t ghp_xxx -r myuser/myrepo -f script.py -d src/script.py -m "Add script"
    
    # Using environment variable for token
    export GITHUB_TOKEN=ghp_xxx
    $0 -r myuser/myrepo -f README.md
EOF
    exit 1
}

while getopts "t:r:f:d:b:m:h" opt; do
    case $opt in
        t) TOKEN="$OPTARG" ;;
        r) REPO="$OPTARG" ;;
        f) FILE="$OPTARG" ;;
        d) DEST="$OPTARG" ;;
        b) BRANCH="$OPTARG" ;;
        m) MESSAGE="$OPTARG" ;;
        h) usage ;;
        *) usage ;;
    esac
done

# Use env var if token not provided
TOKEN="${TOKEN:-$GITHUB_TOKEN}"

# Validation
[[ -z "$TOKEN" ]] && { echo "Error: GitHub token required (-t or GITHUB_TOKEN)"; exit 1; }
[[ -z "$REPO" ]] && { echo "Error: Repository required (-r owner/repo)"; exit 1; }
[[ -z "$FILE" ]] && { echo "Error: File required (-f)"; exit 1; }
[[ ! -f "$FILE" ]] && { echo "Error: File not found: $FILE"; exit 1; }

# Default destination to filename
DEST="${DEST:-$(basename "$FILE")}"

# Encode file content as base64
CONTENT=$(base64 -w 0 "$FILE" 2>/dev/null || base64 "$FILE" | tr -d '\n')

# Check if file exists (get SHA for update)
SHA=$(curl -s -H "Authorization: token $TOKEN" \
    -H "Accept: application/vnd.github+json" \
    "https://api.github.com/repos/$REPO/contents/$DEST?ref=$BRANCH" \
    | grep -o '"sha": *"[^"]*"' | head -1 | cut -d'"' -f4 || true)

# Build JSON payload
if [[ -n "$SHA" ]]; then
    PAYLOAD=$(printf '{"message":"%s","content":"%s","branch":"%s","sha":"%s"}' \
        "$MESSAGE" "$CONTENT" "$BRANCH" "$SHA")
else
    PAYLOAD=$(printf '{"message":"%s","content":"%s","branch":"%s"}' \
        "$MESSAGE" "$CONTENT" "$BRANCH")
fi

# Push file
RESPONSE=$(curl -s -X PUT \
    -H "Authorization: token $TOKEN" \
    -H "Accept: application/vnd.github+json" \
    -H "Content-Type: application/json" \
    -d "$PAYLOAD" \
    "https://api.github.com/repos/$REPO/contents/$DEST")

# Check for errors
if echo "$RESPONSE" | grep -q '"message".*"Bad credentials"'; then
    echo "❌ Error: Invalid GitHub token"
    exit 1
elif echo "$RESPONSE" | grep -q '"message".*"Not Found"'; then
    echo "❌ Error: Repository not found or no access: $REPO"
    exit 1
elif echo "$RESPONSE" | grep -q '"commit"'; then
    COMMIT_SHA=$(echo "$RESPONSE" | grep -o '"sha": *"[^"]*"' | head -1 | cut -d'"' -f4)
    echo "✅ Pushed $FILE → $REPO/$DEST"
    echo "   Commit: ${COMMIT_SHA:0:8}"
else
    echo "❌ Error: $RESPONSE"
    exit 1
fi
