# 手段: 外部の作業環境から専用 SSH 鍵（ForceCommand 強制）経由で、
# このアカウントの t3（pstack）と hermes だけを安全に呼び出す限定窓口を置く。
requires = ["ssh_server", "t3code", "hermes_agent", "agent_links"]
needs = ["linux"]

def user_config(user, owner, agent_links):
    dispatch = shellAppEnv(
        "remote-agent-dispatch",
        [pkg("python3"), pkg("git"), pkg("curl"), pkg("t3code"), pkg("hermes-agent")],
        {
            "REMOTE_AGENT_REPO_ROOT": user.home + "/sagyo",
            "REMOTE_AGENT_STATE_DIR": user.home + "/.local/state/remote-agent-dispatch",
            "REMOTE_AGENT_T3_RUNNER": agent_links.root + "/hermes-skills/autonomous-ai-agents/t3-pstack/scripts/t3-pstack-run.sh",
            "REMOTE_AGENT_T3_BIN": exe("t3code", "t3"),
            "REMOTE_AGENT_HERMES_BIN": exe("hermes-agent", "hermes"),
        },
        concat('exec python3 "', repoPath("modules/home-manager/dev/remote-agent-dispatch.py"), '" "$@"\n'),
    )
    dispatch_exe = concat(dispatch, "/bin/remote-agent-dispatch")
    key = owner.remote_agent_public_key.strip()
    if not key or "\n" in key:
        fail("remote_agent_dispatch: remote_agent_public_key must be a single-line SSH public key")
    authorized_entry = concat('restrict,command="', dispatch_exe, '" ', key)
    return {
        "home": {"home.packages": [dispatch]},
        "nixos": {
            ("users", "users", user.name, "openssh", "authorizedKeys", "keys"): [authorized_entry],
        },
    }
