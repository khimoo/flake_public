# 目的: ローカルの Niri にログインすると、前回のウィンドウ配置から作業を再開する。
requires = ["niri"]
needs = ["nixos_system"]

def writes(gui_apps):
    return [write(
        gui_apps,
        pkg = repoPkg("packages/nirinit"),
        # Slack の旧ウィンドウも復元しない。今はオーバーレイが起動する。
        # 他の常駐アプリはオーバーレイか既存のランチャーに任せる。
        session_restore = ["discord", "Slack", "slack", "twindesk", "Bitwarden", "bitwarden", "lunarclient"],
    )]
