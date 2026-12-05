# 目的: GitHub への push と gh が選ぶ Git プロトコルを SSH に揃える。鍵は配らない。
def user_config():
    return {"home": {
        "programs.git.enable": True,
        # HTTPS の URL は clone / fetch にはそのまま使い、push のときだけ書き換える。
        ("programs", "git", "settings", "url", "git@github.com:", "pushInsteadOf"): "https://github.com/",
        "programs.gh.enable": True,
        "programs.gh.settings.git_protocol": "ssh",
        # gh をパッケージだけで入れていたときと同様、HTTPS の認証設定は変更しない。
        "programs.gh.gitCredentialHelper.enable": False,
    }}
