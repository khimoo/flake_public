# 手段: GitHub App の秘密鍵から、対象リポジトリ限定の 1 時間自動失効トークンを発行する（gh-oneshot-token）。
requires = ["secrets"]

def user_config(user, owner):
    key_path = user.home + "/.config/gh-oneshot/app-key.pem"
    app = shellAppEnv(
        "gh-oneshot-token",
        [pkg("python3"), pkg("openssl")],
        {
            "GH_ONESHOT_APP_ID": str(owner.gh_oneshot_app_id),
            "GH_ONESHOT_INSTALLATION_ID": str(owner.gh_oneshot_installation_id),
            "GH_ONESHOT_PRIVATE_KEY": key_path,
        },
        concat('exec python3 "', repoPath("modules/home-manager/dev/gh-oneshot-token.py"), '" "$@"\n'),
    )
    return {"home": {"home.packages": [app]}}

def writes(user, secrets):
    return [
        write(secrets, {
            "secret": "gh_oneshot_app_key",
            "path": user.home + "/.config/gh-oneshot/app-key.pem",
            "mode": "600",
        }),
    ]
