#!/usr/bin/env python3
"""
Initialize empty GitHub repositories with an initial commit.
Enables subsequent use of github-push on newly created repos.

Usage:
    python github_repo_init.py --token TOKEN --repo owner/repo
    python github_repo_init.py --token TOKEN --repo owner/repo --license MIT --gitignore Python
    python github_repo_init.py --token TOKEN --repo owner/repo --create --private
"""

import argparse
import base64
import json
import os
import sys
import urllib.request
import urllib.error
from datetime import datetime


def github_api_request(url: str, token: str, method: str = "GET", data: dict = None) -> dict | None:
    """Make a GitHub API request."""
    headers = {
        "Authorization": f"token {token}",
        "Accept": "application/vnd.github+json",
        "X-GitHub-Api-Version": "2022-11-28",
        "User-Agent": "github-repo-init-skill",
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
            body = response.read().decode()
            return json.loads(body) if body else {}
    except urllib.error.HTTPError as e:
        error_body = e.read().decode() if e.fp else ""
        if e.code == 404:
            return None
        raise RuntimeError(f"GitHub API error {e.code}: {error_body}")


def repo_exists(token: str, repo: str) -> bool:
    """Check if a repository exists."""
    url = f"https://api.github.com/repos/{repo}"
    result = github_api_request(url, token)
    return result is not None


def repo_is_empty(token: str, repo: str, branch: str) -> bool:
    """Check if a repository has no commits on the given branch."""
    url = f"https://api.github.com/repos/{repo}/git/refs/heads/{branch}"
    result = github_api_request(url, token)
    return result is None


def create_repo(token: str, repo: str, private: bool = False, description: str = None) -> dict:
    """Create a new repository."""
    owner, name = repo.split("/", 1)
    
    # Check if creating for user or org
    user_url = "https://api.github.com/user"
    user_data = github_api_request(user_url, token)
    
    if user_data["login"] == owner:
        # User repo
        url = "https://api.github.com/user/repos"
    else:
        # Org repo
        url = f"https://api.github.com/orgs/{owner}/repos"
    
    data = {
        "name": name,
        "private": private,
        "auto_init": False,  # We'll initialize ourselves
    }
    if description:
        data["description"] = description
    
    return github_api_request(url, token, method="POST", data=data)


def get_license_content(license_type: str, token: str) -> str | None:
    """Fetch license template from GitHub."""
    url = f"https://api.github.com/licenses/{license_type.lower()}"
    result = github_api_request(url, token)
    if result and "body" in result:
        # Replace placeholders
        body = result["body"]
        year = datetime.now().year
        body = body.replace("[year]", str(year))
        body = body.replace("[yyyy]", str(year))
        body = body.replace("[fullname]", "")
        body = body.replace("[name of copyright owner]", "")
        return body
    return None


def get_gitignore_content(template: str, token: str) -> str | None:
    """Fetch .gitignore template from GitHub."""
    url = f"https://api.github.com/gitignore/templates/{template}"
    result = github_api_request(url, token)
    if result and "source" in result:
        return result["source"]
    return None


def init_repo(
    token: str,
    repo: str,
    branch: str = "main",
    readme: str = None,
    license_type: str = None,
    gitignore: str = None,
    message: str = None
) -> dict:
    """Initialize an empty repository with an initial commit."""
    
    # Build file tree
    tree_items = []
    
    # README.md
    repo_name = repo.split("/")[-1]
    readme_content = readme if readme else f"# {repo_name}\n"
    tree_items.append({
        "path": "README.md",
        "mode": "100644",
        "type": "blob",
        "content": readme_content
    })
    
    # LICENSE
    if license_type:
        license_content = get_license_content(license_type, token)
        if license_content:
            tree_items.append({
                "path": "LICENSE",
                "mode": "100644",
                "type": "blob",
                "content": license_content
            })
        else:
            print(f"  ⚠️  License template '{license_type}' not found, skipping")
    
    # .gitignore
    if gitignore:
        gitignore_content = get_gitignore_content(gitignore, token)
        if gitignore_content:
            tree_items.append({
                "path": ".gitignore",
                "mode": "100644",
                "type": "blob",
                "content": gitignore_content
            })
        else:
            print(f"  ⚠️  .gitignore template '{gitignore}' not found, skipping")
    
    # Create tree
    tree_url = f"https://api.github.com/repos/{repo}/git/trees"
    tree_data = github_api_request(tree_url, token, method="POST", data={
        "tree": tree_items
    })
    
    # Create commit (no parents for initial commit)
    commit_message = message or "Initial commit"
    commit_url = f"https://api.github.com/repos/{repo}/git/commits"
    commit_data = github_api_request(commit_url, token, method="POST", data={
        "message": commit_message,
        "tree": tree_data["sha"]
    })
    
    # Create branch reference
    ref_url = f"https://api.github.com/repos/{repo}/git/refs"
    github_api_request(ref_url, token, method="POST", data={
        "ref": f"refs/heads/{branch}",
        "sha": commit_data["sha"]
    })
    
    # Set default branch
    repo_url = f"https://api.github.com/repos/{repo}"
    github_api_request(repo_url, token, method="PATCH", data={
        "default_branch": branch
    })
    
    return {
        "commit_sha": commit_data["sha"],
        "branch": branch,
        "files": [item["path"] for item in tree_items]
    }


def main():
    parser = argparse.ArgumentParser(
        description="Initialize empty GitHub repositories with an initial commit"
    )
    parser.add_argument(
        "--token", "-t",
        help="GitHub personal access token (or use GITHUB_TOKEN env var)"
    )
    parser.add_argument(
        "--repo", "-r",
        required=True,
        help="Repository in 'owner/repo' format"
    )
    parser.add_argument(
        "--branch", "-b",
        default="main",
        help="Default branch name (default: main)"
    )
    parser.add_argument(
        "--readme",
        help="README.md content (default: '# repo-name')"
    )
    parser.add_argument(
        "--license",
        dest="license_type",
        help="License type (e.g., MIT, Apache-2.0, GPL-3.0)"
    )
    parser.add_argument(
        "--gitignore",
        help=".gitignore template (e.g., Python, Node, Go)"
    )
    parser.add_argument(
        "--create",
        action="store_true",
        help="Create the repository if it doesn't exist"
    )
    parser.add_argument(
        "--private",
        action="store_true",
        help="Make new repo private (only with --create)"
    )
    parser.add_argument(
        "--description",
        help="Repository description (only with --create)"
    )
    parser.add_argument(
        "--message", "-m",
        help="Initial commit message"
    )
    
    args = parser.parse_args()
    
    # Get token
    token = args.token or os.environ.get("GITHUB_TOKEN")
    if not token:
        print("Error: GitHub token required (--token or GITHUB_TOKEN env var)", file=sys.stderr)
        sys.exit(1)
    
    try:
        # Check if repo exists
        if not repo_exists(token, args.repo):
            if args.create:
                print(f"Creating repository: {args.repo}")
                create_repo(token, args.repo, args.private, args.description)
                print(f"  ✅ Repository created")
            else:
                print(f"❌ Repository not found: {args.repo}", file=sys.stderr)
                print("   Use --create to create it", file=sys.stderr)
                sys.exit(1)
        
        # Check if repo is empty
        if not repo_is_empty(token, args.repo, args.branch):
            print(f"❌ Repository already has commits on '{args.branch}'", file=sys.stderr)
            print("   Use github-push to add files to existing repos", file=sys.stderr)
            sys.exit(1)
        
        # Initialize repo
        print(f"Initializing: {args.repo}")
        result = init_repo(
            token=token,
            repo=args.repo,
            branch=args.branch,
            readme=args.readme,
            license_type=args.license_type,
            gitignore=args.gitignore,
            message=args.message
        )
        
        print(f"  ✅ Initialized with {len(result['files'])} file(s)")
        for f in result['files']:
            print(f"     - {f}")
        print(f"  📌 Branch: {result['branch']}")
        print(f"  🔗 Commit: {result['commit_sha'][:8]}")
        print(f"\n✅ Ready for github-push!")
    
    except RuntimeError as e:
        print(f"❌ Error: {e}", file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()
