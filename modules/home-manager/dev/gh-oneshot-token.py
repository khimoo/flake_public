#!/usr/bin/env python3
"""Mint a 1-hour GitHub App Installation Access Token scoped to specific repositories.

Uses only the Python standard library and openssl (no third-party packages).
"""
import argparse
import base64
import json
import os
import subprocess
import sys
import time
import urllib.error
import urllib.request


DEFAULT_PERMISSIONS = {
    "contents": "write",
    "pull_requests": "write",
    "actions": "read",
}

READONLY_PERMISSIONS = {
    "contents": "read",
}


def b64url(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode("ascii")


def normalize_repo_name(raw: str) -> str:
    """Accept 'repo' or 'owner/repo' and return the repository name only."""
    cleaned = raw.strip().removesuffix(".git").strip("/")
    if not cleaned:
        raise ValueError("repository name must not be empty")
    parts = cleaned.split("/")
    if len(parts) > 2 or any(not p for p in parts):
        raise ValueError(f"invalid repository specifier: {raw!r}")
    return parts[-1]


def build_request_body(repos: list[str], readonly: bool = False) -> dict:
    if not repos:
        raise ValueError("at least one repository must be specified")
    normalized = [normalize_repo_name(r) for r in repos]
    permissions = dict(READONLY_PERMISSIONS if readonly else DEFAULT_PERMISSIONS)
    return {
        "repositories": normalized,
        "permissions": permissions,
    }


def make_jwt(app_id: str, key_path: str, now: int | None = None) -> str:
    ts = int(time.time()) if now is None else int(now)
    header = b64url(json.dumps({"alg": "RS256", "typ": "JWT"}, separators=(",", ":")).encode("utf-8"))
    payload = b64url(
        json.dumps({"iat": ts - 60, "exp": ts + 540, "iss": str(app_id)}, separators=(",", ":")).encode("utf-8")
    )
    signing_input = f"{header}.{payload}".encode("ascii")
    sig = subprocess.check_output(
        ["openssl", "dgst", "-sha256", "-sign", key_path],
        input=signing_input,
    )
    return f"{header}.{payload}.{b64url(sig)}"


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        prog="gh-oneshot-token",
        description="Mint a 1-hour GitHub App token scoped to explicitly listed repositories.",
    )
    parser.add_argument(
        "repos",
        nargs="+",
        help="Target repository name(s) (e.g. flake_public or khimoo/flake_public). Required to prevent all-repo tokens.",
    )
    parser.add_argument(
        "--ro",
        action="store_true",
        help="Restrict token permissions to contents:read only.",
    )
    parser.add_argument(
        "--raw",
        action="store_true",
        help="Print only the raw token string to stdout (useful for piping to clipboard).",
    )
    return parser.parse_args(argv)


def mint_token(app_id: str, installation_id: str, key_path: str, repos: list[str], readonly: bool) -> dict:
    jwt_token = make_jwt(app_id, key_path)
    url = f"https://api.github.com/app/installations/{installation_id}/access_tokens"
    payload = build_request_body(repos, readonly=readonly)
    body = json.dumps(payload).encode("utf-8")
    req = urllib.request.Request(
        url,
        data=body,
        method="POST",
        headers={
            "Authorization": f"Bearer {jwt_token}",
            "Accept": "application/vnd.github+json",
            "Content-Type": "application/json",
            "X-GitHub-Api-Version": "2022-11-28",
            "User-Agent": "gh-oneshot-token",
        },
    )
    with urllib.request.urlopen(req, timeout=30) as resp:
        return json.loads(resp.read().decode("utf-8"))


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)
    try:
        app_id = os.environ["GH_ONESHOT_APP_ID"]
        installation_id = os.environ["GH_ONESHOT_INSTALLATION_ID"]
        key_path = os.environ["GH_ONESHOT_PRIVATE_KEY"]
    except KeyError as exc:
        print(f"gh-oneshot-token: missing required environment variable: {exc.args[0]}", file=sys.stderr)
        return 2

    if not os.path.isfile(key_path):
        print(f"gh-oneshot-token: private key not found: {key_path}", file=sys.stderr)
        return 1

    try:
        data = mint_token(app_id, installation_id, key_path, args.repos, readonly=args.ro)
    except ValueError as exc:
        print(f"gh-oneshot-token: {exc}", file=sys.stderr)
        return 2
    except urllib.error.HTTPError as exc:
        detail = exc.read().decode("utf-8", errors="replace").strip()
        print(f"gh-oneshot-token: GitHub API returned HTTP {exc.code}: {detail}", file=sys.stderr)
        return 1

    token = data["token"]
    if args.raw:
        print(token)
    else:
        repos = [normalize_repo_name(r) for r in args.repos]
        mode = "read-only" if args.ro else "read/write (PR)"
        print(f"repos: {', '.join(repos)}")
        print(f"mode: {mode}")
        print(f"expires_at: {data.get('expires_at', '')}")
        print(f"token: {token}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
