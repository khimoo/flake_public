# 手段: 外部の作業環境（Web 版 Gemini の Tasks VM 等）から、Tailscale Funnel（HTTPS）＋1 時間失効 HMAC トークン経由で、
# このアカウントの t3（pstack）と hermes だけを安全に呼び出す限定窓口（127.0.0.1:8785）を常駐させる。
requires = ["tailscale", "t3code", "hermes_agent", "agent_links"]
needs = ["linux"]

def user_config(user, agent_links):
    env = {
        "REMOTE_AGENT_REPO_ROOT": user.home + "/sagyo",
        "REMOTE_AGENT_STATE_DIR": user.home + "/.local/state/remote-agent-dispatch",
        "REMOTE_AGENT_T3_RUNNER": agent_links.root + "/hermes-skills/autonomous-ai-agents/t3-pstack/scripts/t3-pstack-run.sh",
        "REMOTE_AGENT_T3_BIN": exe("t3code", "t3"),
        "REMOTE_AGENT_HERMES_BIN": exe("hermes-agent", "hermes"),
        "REMOTE_AGENT_TAILSCALE_BIN": exe("tailscale", "tailscale"),
        "REMOTE_AGENT_LISTEN": "127.0.0.1:8785",
    }
    script = repoPath("modules/home-manager/dev/remote-agent-dispatch.py")
    deps = [
        pkg("python3"), pkg("git"), pkg("bubblewrap"), pkg("nix"), pkg("bash"),
        pkg("coreutils"), pkg("cmake"), pkg("ripgrep"), pkg("fd"), pkg("curl"),
        pkg("t3code"), pkg("hermes-agent"), pkg("tailscale"),
    ]
    dispatch = shellAppEnv("remote-agent-dispatch", deps, env, concat('exec python3 "', script, '" "$@"\n'))
    mint = shellAppEnv("remote-agent-token", deps, env, concat('exec python3 "', script, '" --mint-token "$@"\n'))
    dispatch_exe = concat(dispatch, "/bin/remote-agent-dispatch")
    return {
        "home": {
            "home.packages": [dispatch, mint],
            "systemd.user.services.remote-agent-dispatch": {
                "Unit": {"Description": "限定エージェント呼び出し HTTP 窓口（127.0.0.1:8785、Tailscale Funnel 背後で動作）"},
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
