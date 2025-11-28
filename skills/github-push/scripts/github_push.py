#!/usr/bin/env python3
"""
Push files to a GitHub repository using the GitHub REST API.
Supports creating/updating files via commits.

Usage:
    python github_push.py --token TOKEN --repo owner/repo --file path/to/file --dest path/in/repo [--message "commit msg"] [--branch main]
    
    # Push multiple files
    python github_push.py --token TOKEN --repo owner/repo --files file1.py:dest1.py file2.py:dest2.py
    
Environment variables:
    GITHUB_TOKEN: Can be used instead of --token
"""

import argparse
import base64
import json
import os
import sys
import urllib.request
import urllib.error


def github_api_request(url: str, token: str, method: str = "GET", data: dict = None) -> dict:
    """Make a GitHub API request."""
    headers = {
        "Authorization": f"token {token}",
        "Accept": "application/vnd.github+json",
        "X-GitHub-Api-Version": "2022-11-28",
        "User-Agent": "github-push-skill",
    }
    if data:
        headers["Content-Type"] = "application/json"
    
    req = urllib.request.Request(
        url,
        data=json.dumps(data).encode() if data else None,
        headers=headers,
        method=method
    )
    
    try:
        with urllib.request.urlopen(req) as response:
            return json.loads(response.read().decode())
    except urllib.error.HTTPError as e:
        error_body = e.read().decode() if e.fp else ""
        raise RuntimeError(f"GitHub API error {e.code}: {error_body}")


def get_file_sha(token: str, repo: str, path: str, branch: str) -> str | None:
    """Get the SHA of an existing file (needed for updates)."""
    url = f"https://api.github.com/repos/{repo}/contents/{path}?ref={branch}"
    try:
        response = github_api_request(url, token)
        return response.get("sha")
    except RuntimeError as e:
        if "404" in str(e):
            return None
        raise


def push_file(token: str, repo: str, local_path: str, dest_path: str, 
              message: str, branch: str) -> dict:
    """Push a single file to the repository."""
    # Read and encode file content
    with open(local_path, "rb") as f:
        content = base64.b64encode(f.read()).decode()
    
    # Check if file exists (need SHA for updates)
    sha = get_file_sha(token, repo, dest_path, branch)
    
    url = f"https://api.github.com/repos/{repo}/contents/{dest_path}"
    data = {
        "message": message,
        "content": content,
        "branch": branch,
    }
    if sha:
        data["sha"] = sha
    
    return github_api_request(url, token, method="PUT", data=data)


def push_files_batch(token: str, repo: str, files: list[tuple[str, str]], 
                     message: str, branch: str) -> dict:
    """Push multiple files in a single commit using the Git Data API."""
    # Get the latest commit SHA for the branch
    ref_url = f"https://api.github.com/repos/{repo}/git/refs/heads/{branch}"
    ref_data = github_api_request(ref_url, token)
    latest_commit_sha = ref_data["object"]["sha"]
    
    # Get the tree SHA of the latest commit
    commit_url = f"https://api.github.com/repos/{repo}/git/commits/{latest_commit_sha}"
    commit_data = github_api_request(commit_url, token)
    base_tree_sha = commit_data["tree"]["sha"]
    
    # Create blobs for each file
    tree_items = []
    for local_path, dest_path in files:
        with open(local_path, "rb") as f:
            content = base64.b64encode(f.read()).decode()
        
        blob_url = f"https://api.github.com/repos/{repo}/git/blobs"
        blob_data = github_api_request(blob_url, token, method="POST", data={
            "content": content,
            "encoding": "base64"
        })
        
        tree_items.append({
            "path": dest_path,
            "mode": "100644",
            "type": "blob",
            "sha": blob_data["sha"]
        })
    
    # Create a new tree
    tree_url = f"https://api.github.com/repos/{repo}/git/trees"
    tree_data = github_api_request(tree_url, token, method="POST", data={
        "base_tree": base_tree_sha,
        "tree": tree_items
    })
    
    # Create a new commit
    new_commit_url = f"https://api.github.com/repos/{repo}/git/commits"
    new_commit_data = github_api_request(new_commit_url, token, method="POST", data={
        "message": message,
        "tree": tree_data["sha"],
        "parents": [latest_commit_sha]
    })
    
    # Update the branch reference
    update_ref_url = f"https://api.github.com/repos/{repo}/git/refs/heads/{branch}"
    github_api_request(update_ref_url, token, method="PATCH", data={
        "sha": new_commit_data["sha"]
    })
    
    return {
        "commit_sha": new_commit_data["sha"],
        "files_pushed": len(files),
        "branch": branch
    }


def main():
    parser = argparse.ArgumentParser(description="Push files to GitHub repository")
    parser.add_argument("--token", help="GitHub personal access token (or use GITHUB_TOKEN env var)")
    parser.add_argument("--repo", required=True, help="Repository in 'owner/repo' format")
    parser.add_argument("--branch", default="main", help="Target branch (default: main)")
    parser.add_argument("--message", "-m", default="Update via github-push skill", help="Commit message")
    
    # Single file mode
    parser.add_argument("--file", help="Local file to push")
    parser.add_argument("--dest", help="Destination path in repository")
    
    # Multi-file mode
    parser.add_argument("--files", nargs="+", help="Files as 'local:dest' pairs")
    
    args = parser.parse_args()
    
    # Get token
    token = args.token or os.environ.get("GITHUB_TOKEN")
    if not token:
        print("Error: GitHub token required (--token or GITHUB_TOKEN env var)", file=sys.stderr)
        sys.exit(1)
    
    try:
        if args.files:
            # Multi-file batch mode
            file_pairs = []
            for f in args.files:
                if ":" in f:
                    local, dest = f.split(":", 1)
                else:
                    local = dest = f
                file_pairs.append((local, dest))
            
            result = push_files_batch(token, args.repo, file_pairs, args.message, args.branch)
            print(f"✅ Pushed {result['files_pushed']} files to {args.repo}@{result['branch']}")
            print(f"   Commit: {result['commit_sha'][:8]}")
        
        elif args.file:
            # Single file mode
            dest = args.dest or os.path.basename(args.file)
            result = push_file(token, args.repo, args.file, dest, args.message, args.branch)
            print(f"✅ Pushed {args.file} → {args.repo}/{dest}")
            print(f"   Commit: {result['commit']['sha'][:8]}")
        
        else:
            print("Error: Specify --file or --files", file=sys.stderr)
            sys.exit(1)
    
    except RuntimeError as e:
        print(f"❌ Error: {e}", file=sys.stderr)
        sys.exit(1)
    except FileNotFoundError as e:
        print(f"❌ File not found: {e}", file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()
