{
  config,
  lib,
  pkgs,
  ...
}:
let
  agent_links = import ./agent_links.nix {
    inherit lib;
    root = config.local.owner.agent_config_root;
    home = config.home.homeDirectory;
  };
  agent_sync = import ./agent_sync.nix { };
in
let
  inherit (agent_links) root;
  claude_skills = "${config.home.homeDirectory}/${agent_sync.claude_skills}";
  launcher_dir = "${config.home.homeDirectory}/.local/share/agent-launchers/bin";
  sync = pkgs.writeShellApplication {
    name = "agent-sync";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.gnugrep
      pkgs.jq
    ];
    runtimeEnv = {
      inherit root launcher_dir;
      state_dir = "${config.home.homeDirectory}/.local/state/agent-sync";
      codex_dir = "${config.home.homeDirectory}/.codex";
      settings_file = "${config.home.homeDirectory}/.claude/settings.json";
      home_dir = config.home.homeDirectory;
      claude_skills_dir = claude_skills;
      claude_bin = lib.getExe' pkgs.claude-code "claude";
      codex_bin = lib.getExe' pkgs.codex "codex";
      python_bin = lib.getExe' (pkgs.python3.withPackages (ps: [ ps.pyyaml ])) "python3";
      codex_launch = "${./codex-launch.py}";
      hermes_external_skills = "${./hermes-external-skills.py}";
    };
    text = builtins.readFile ./agent-sync.sh;
  };
  syncExe = "${sync}/bin/agent-sync";
in
{
  imports = [ ./home-file-guard.nix ];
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
}
