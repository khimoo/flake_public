# 目的: Gemini Web の利用枠を、agx 経由で MCP、Antigravity の /gemini-web* サブエージェント、ローカルのモデル窓口として使う（docs/howtouse/agx.md）。
# Chrome は agx login --cdp-login の専用プロファイルでログインを自動更新するために使い、普段の Zen のプロファイルと分ける。
requires = ["antigravity_cli", "google_chrome"]
needs = ["x86_64_linux"]

def user_config():
    agx = repoPkg("packages/agx")
    return {"home": {
        "home.packages": [agx],
        ("home", "file", ".gemini/config/plugins/agx-relay", "source"): concat(agx, "/share/agx/agx-relay"),
    }}
