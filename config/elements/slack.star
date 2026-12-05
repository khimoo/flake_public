# 手段: Slack で連絡する。
requires = ["gui"]

def user_config():
    # 起動はオーバーレイに任せ、ブラウザ認証の URL スキームだけ既定を指定する。
    return {"home": {
        "home.packages": [pkg("slack")],
        "xdg.mimeApps.enable": True,
        "xdg.mimeApps.defaultApplications": {"x-scheme-handler/slack": "slack.desktop"},
    }}
