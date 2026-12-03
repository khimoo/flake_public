#!/usr/bin/env python3
"""Mint a single-use, ephemeral, tag-scoped Tailscale auth key via OAuth Client credentials.

Uses only the Python standard library.
"""
import argparse
import json
import os
import sys
import urllib.error
import urllib.parse
import urllib.request


def normalize_tag(raw: str) -> str:
    tag = raw.strip()
    if not tag:
        raise ValueError("tag must not be empty")
    if not tag.startswith("tag:"):
        tag = f"tag:{tag}"
    name = tag[4:]
    if not name or any(c.isspace() for c in name):
        raise ValueError(f"invalid Tailscale tag: {raw!r}")
    return tag


def build_key_request(tags: list[str], expiry_seconds: int, description: str) -> dict:
    if not tags:
        raise ValueError("at least one tag is required")
    if expiry_seconds < 60 or expiry_seconds > 86400:
        raise ValueError("expiry_seconds must be between 60 and 86400")
    normalized = [normalize_tag(t) for t in tags]
    return {
        "capabilities": {
            "devices": {
                "create": {
                    "reusable": False,
                    "ephemeral": True,
                    "preauthorized": True,
                    "tags": normalized,
                }
            }
        },
        "expirySeconds": int(expiry_seconds),
        "description": description,
    }


def fetch_oauth_token(client_id: str, client_secret: str) -> str:
    body = urllib.parse.urlencode(
        {
            "client_id": client_id,
            "client_secret": client_secret,
            "grant_type": "client_credentials",
        }
    ).encode("utf-8")
    req = urllib.request.Request(
        "https://api.tailscale.com/api/v2/oauth/token",
        data=body,
        method="POST",
        headers={
            "Content-Type": "application/x-www-form-urlencoded",
            "User-Agent": "ts-oneshot-key",
        },
    )
    with urllib.request.urlopen(req, timeout=30) as resp:
        data = json.loads(resp.read().decode("utf-8"))
    return data["access_token"]


def create_auth_key(access_token: str, payload: dict) -> dict:
    req = urllib.request.Request(
        "https://api.tailscale.com/api/v2/tailnet/-/keys",
        data=json.dumps(payload).encode("utf-8"),
        method="POST",
        headers={
            "Authorization": f"Bearer {access_token}",
            "Content-Type": "application/json",
            "User-Agent": "ts-oneshot-key",
        },
    )
    with urllib.request.urlopen(req, timeout=30) as resp:
        return json.loads(resp.read().decode("utf-8"))


def parse_args(argv: list[str] | None = None, default_tag: str = "tag:gemini-vm") -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        prog="ts-oneshot-key",
        description="Mint a single-use, ephemeral Tailscale auth key via OAuth.",
    )
    parser.add_argument(
        "--tag",
        action="append",
        dest="tags",
        help=f"Tailscale ACL tag to attach (repeatable; default: {default_tag}).",
    )
    parser.add_argument(
        "--expiry",
        type=int,
        default=1800,
        help="Key expiry in seconds (60..86400, default: 1800).",
    )
    parser.add_argument(
        "--description",
        default="ts-oneshot-key",
        help="Description attached to the Tailscale auth key.",
    )
    parser.add_argument(
        "--raw",
        action="store_true",
        help="Print only the raw auth key string to stdout.",
    )
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    default_tag = os.environ.get("TS_ONESHOT_DEFAULT_TAG", "tag:gemini-vm")
    args = parse_args(argv, default_tag=default_tag)
    tags = args.tags or [default_tag]

    try:
        client_id = os.environ["TS_ONESHOT_CLIENT_ID"]
        secret_file = os.environ["TS_ONESHOT_CLIENT_SECRET_FILE"]
    except KeyError as exc:
        print(f"ts-oneshot-key: missing required environment variable: {exc.args[0]}", file=sys.stderr)
        return 2

    if not os.path.isfile(secret_file):
        print(f"ts-oneshot-key: client secret file not found: {secret_file}", file=sys.stderr)
        return 1

    with open(secret_file, "r", encoding="utf-8") as fh:
        client_secret = fh.read().strip()
    if not client_secret:
        print(f"ts-oneshot-key: client secret file is empty: {secret_file}", file=sys.stderr)
        return 1

    try:
        payload = build_key_request(tags, args.expiry, args.description)
        access_token = fetch_oauth_token(client_id, client_secret)
        data = create_auth_key(access_token, payload)
    except ValueError as exc:
        print(f"ts-oneshot-key: {exc}", file=sys.stderr)
        return 2
    except urllib.error.HTTPError as exc:
        detail = exc.read().decode("utf-8", errors="replace").strip()
        print(f"ts-oneshot-key: Tailscale API returned HTTP {exc.code}: {detail}", file=sys.stderr)
        return 1

    key = data["key"]
    if args.raw:
        print(key)
    else:
        print(f"tags: {', '.join(payload['capabilities']['devices']['create']['tags'])}")
        print(f"expires: {data.get('expires', '')}")
        print(f"TS_AUTHKEY={key}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
