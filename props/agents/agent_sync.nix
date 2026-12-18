{
  config,
  lib,
  pkgs,
}:
{
  needs = [ "linux" ];
  public =
    { }:
    # ~/.claude/skills の向け先（ホームからの相対パス）。個人スキルは agent-sync が、pstack-t3 のカタログは t3code が並べる。
    {
      claude_skills = ".local/share/agent-skills/claude";
    };
  home =
    {
      user,
      agent_links,
      agent_sync,
    }:
    let
      inherit (agent_links) root;
      claude_skills = "${user.home}/${agent_sync.claude_skills}";
      launcher_dir = "${user.home}/.local/share/agent-launchers/bin";
      sync = pkgs.writeShellApplication {
        name = "agent-sync";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.gnugrep
          pkgs.jq
        ];
        runtimeEnv = {
          inherit root launcher_dir;
          state_dir = "${user.home}/.local/state/agent-sync";
          codex_dir = "${user.home}/.codex";
          settings_file = "${user.home}/.claude/settings.json";
          home_dir = user.home;
          claude_skills_dir = claude_skills;
          claude_bin = lib.getExe' pkgs.claude-code "claude";
          codex_bin = lib.getExe' pkgs.codex "codex";
          python_bin = lib.getExe' pkgs.python3 "python3";
        };
        text = builtins.readFile ../../modules/home-manager/dev/agent-sync.sh;
      };
      syncExe = "${sync}/bin/agent-sync";
    in
    {
      imports = [ ../../modules/home-manager/home-file-guard.nix ];
      # 設定 repo を直接指さず、個人スキルと pstack-t3 のカタログを並べた実体のディレクトリを Claude Code に読ませる。
      home.file.".claude/skills".source = config.lib.file.mkOutOfStoreSymlink claude_skills;
      # 以前の世代の Home Manager のリンク以外があれば、.bak に退避させずに switch を止める。
      homeFileGuard.targets = [ ".claude/skills" ];
      home.packages = [ sync ];
      home.sessionPath = [ launcher_dir ];
      # JSON が壊れていても switch は止めず、ユーザー設定を保持する。
      home.activation.agentSync = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
        if [ -n "''${DRY_RUN_CMD:-}" ]; then
          ${syncExe} --dry-run || true
        else
          ${syncExe} || echo "agent-sync が失敗した。設定 repo の内容を確かめて agent-sync を実行し直す" >&2
        fi
      '';
      systemd.user.paths.agent-sync = {
        Unit = {
          Description = "エージェント設定 repo のプロファイル、設定、個人スキルの変更を反映する";
        };
        Path = {
          PathChanged = [
            "${root}/claude/profiles"
            "${root}/claude/settings.json"
            "${root}/codex"
            "${root}/shared/skills"
          ];
          Unit = "agent-sync.service";
        };
        Install = {
          WantedBy = [ "default.target" ];
        };
      };
      systemd.user.services.agent-sync = {
        Unit = {
          Description = "エージェント設定 repo のプロファイル、設定、個人スキルを反映する";
        };
        Service = {
          Type = "oneshot";
          ExecStart = syncExe;
        };
      };
    };
}
