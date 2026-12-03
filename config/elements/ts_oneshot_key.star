# 手段: Tailscale OAuth Client から使い切り・Ephemeral・タグ固定の Auth Key を発行する（ts-oneshot-key）。
requires = ["secrets"]

def user_config(user, owner):
    secret_path = user.home + "/.config/ts-oneshot/client-secret"
    app = shellAppEnv(
        "ts-oneshot-key",
        [pkg("python3")],
        {
            "TS_ONESHOT_CLIENT_ID": str(owner.ts_oneshot_client_id),
            "TS_ONESHOT_CLIENT_SECRET_FILE": secret_path,
            "TS_ONESHOT_DEFAULT_TAG": str(getattr(owner, "ts_oneshot_default_tag", "tag:gemini-vm")),
        },
        concat('exec python3 "', repoPath("modules/home-manager/dev/ts-oneshot-key.py"), '" "$@"\n'),
    )
    return {"home": {"home.packages": [app]}}

def writes(user, secrets):
    return [
        write(secrets, {
            "secret": "ts_oneshot_client_secret",
            "path": user.home + "/.config/ts-oneshot/client-secret",
            "mode": "600",
        }),
    ]
