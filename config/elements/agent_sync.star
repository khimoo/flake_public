needs = ["linux"]

def public():
    # ~/.claude/skills の向け先（ホームからの相対パス）。個人スキルは agent-sync が、pstack-t3 のカタログは t3code が並べる。
    return {"claude_skills": ".local/share/agent-skills/claude"}

def user_config(user, agent_links, agent_sync):
    root = agent_links.root
    claude_skills = user.home + "/" + agent_sync.claude_skills
    launcher_dir = user.home + "/.local/share/agent-launchers/bin"
    sync = shellAppEnv("agent-sync", [pkg("coreutils"), pkg("gnugrep"), pkg("jq")], {
        "root": root,
        "launcher_dir": launcher_dir,
        "state_dir": user.home + "/.local/state/agent-sync",
        "codex_dir": user.home + "/.codex",
        "settings_file": user.home + "/.claude/settings.json",
        "home_dir": user.home,
        "claude_skills_dir": claude_skills,
        "claude_bin": exe("claude-code", "claude"),
        "codex_bin": exe("codex", "codex"),
        "python_bin": exe("python3", "python3"),
    }, repoText("modules/home-manager/dev/agent-sync.sh"))
    sync_exe = concat(sync, "/bin/agent-sync")
    home = {
        # 設定 repo を直接指さず、個人スキルと pstack-t3 のカタログを並べた実体のディレクトリを Claude Code に読ませる。
        ("home", "file", ".claude/skills", "source"): outOfStoreLink(claude_skills),
        # 以前の世代の Home Manager のリンク以外があれば、.bak に退避させずに switch を止める。
        "homeFileGuard.targets": [".claude/skills"],
        "home.packages": [sync],
        "home.sessionPath": [launcher_dir],
        # JSON が壊れていても switch は止めず、ユーザー設定を保持する。
        "home.activation.agentSync": activation(["linkGeneration"], concat(
            'if [ -n "${DRY_RUN_CMD:-}" ]; then\n  ', sync_exe, ' --dry-run || true\nelse\n  ',
            sync_exe, ' || echo "agent-sync が失敗した。設定 repo の内容を確かめて agent-sync を実行し直す" >&2\nfi\n',
        )),
    }
    home["systemd.user.paths.agent-sync"] = {
        "Unit": {"Description": "エージェント設定 repo のプロファイル、設定、個人スキルの変更を反映する"},
        "Path": {
            "PathChanged": [root + "/claude/profiles", root + "/claude/settings.json", root + "/codex", root + "/shared/skills"],
            "Unit": "agent-sync.service",
        },
        "Install": {"WantedBy": ["default.target"]},
    }
    home["systemd.user.services.agent-sync"] = {
        "Unit": {"Description": "エージェント設定 repo のプロファイル、設定、個人スキルを反映する"},
        "Service": {"Type": "oneshot", "ExecStart": sync_exe},
    }
    return {"home_imports": [repoModule("modules/home-manager/home-file-guard.nix")], "home": home}
