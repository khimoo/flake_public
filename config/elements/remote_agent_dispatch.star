# 手段: 外部の作業環境（Web 版 Gemini の Tasks VM 等）から、Tailscale Funnel（HTTPS）＋1 時間失効 HMAC トークン経由で、
# コマンド実行（--detach 含む）とファイル読み書きを行う薄い HTTP 窓口（127.0.0.1:8785）と、課金枠確認コマンド agent-quota を導入する。
requires = ["tailscale"]
needs = ["linux"]

def user_config(user):
    env = {
        "REMOTE_AGENT_REPO_ROOT": user.home + "/sagyo",
        "REMOTE_AGENT_STATE_DIR": user.home + "/.local/state/remote-agent-dispatch",
        "REMOTE_AGENT_TAILSCALE_BIN": exe("tailscale", "tailscale"),
        "REMOTE_AGENT_LISTEN": "127.0.0.1:8785",
    }
    dispatch_script = repoPath("modules/home-manager/dev/remote-agent-dispatch.py")
    quota_script = repoPath("modules/home-manager/dev/agent-quota.py")
    deps = [pkg("python3"), pkg("bash"), pkg("tailscale")]
    dispatch = shellAppEnv("remote-agent-dispatch", deps, env, concat('exec python3 "', dispatch_script, '" "$@"\n'))
    mint = shellAppEnv("remote-agent-token", deps, env, concat('exec python3 "', dispatch_script, '" --mint-token "$@"\n'))
    quota = shellAppEnv("agent-quota", [pkg("python3")], {}, concat('exec python3 "', quota_script, '" "$@"\n'))
    dispatch_exe = concat(dispatch, "/bin/remote-agent-dispatch")
    return {
        "home": {
            "home.packages": [dispatch, mint, quota],
            "systemd.user.services.remote-agent-dispatch": {
                "Unit": {"Description": "外部作業環境向けコマンド・ファイル操作 HTTP 窓口（127.0.0.1:8785、Tailscale Funnel 背後で動作）"},
                "Service": {
                    "ExecStart": concat(dispatch_exe, " --serve --listen 127.0.0.1:8785"),
                    "Environment": ["PATH=%h/.local/share/agent-launchers/bin:/etc/profiles/per-user/%u/bin:/run/current-system/sw/bin:/run/wrappers/bin"],
                    "Restart": "on-failure",
                    "RestartSec": 5,
                },
                "Install": {"WantedBy": ["default.target"]},
            },
        },
    }
