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
  agreed =
    path: values:
    if lib.all (value: value == lib.head values) values then
      lib.head values
    else
      throw "local.claude.settings: 複数の機能が ${path} に違う値を設定している";
  nix_settings = lib.zipAttrsWith (
    key: values:
    if key == "hooks" then
      lib.zipAttrsWith (_: lib.concatLists) values
    else if lib.all lib.isAttrs values then
      lib.zipAttrsWith (subkey: agreed "${key}.${subkey}") values
    else
      agreed key values
  ) (lib.attrValues config.local.claude.settings);
in
let
  inherit (agent_links) root;
  claude_skills = "${config.home.homeDirectory}/${agent_sync.claude_skills}";
  launcher_dir = "${config.home.homeDirectory}/.local/share/agent-launchers/bin";
  hermes = lib.findFirst (package: lib.getName package == "hermes-agent") null config.home.packages;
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
      nix_settings_file = "${pkgs.writeText "claude-nix-settings.json" (builtins.toJSON nix_settings)}";
      home_dir = config.home.homeDirectory;
      claude_skills_dir = claude_skills;
      claude_bin = lib.getExe' pkgs.claude-code "claude";
      codex_bin = lib.getExe' pkgs.codex "codex";
      python_bin = lib.getExe' (pkgs.python3.withPackages (ps: [ ps.pyyaml ])) "python3";
      codex_launch = "${./codex-launch.py}";
      hermes_external_skills = "${./hermes-external-skills.py}";
      hermes_bin = lib.optionalString (hermes != null) (lib.getExe' hermes "hermes");
    };
    text = builtins.readFile ./agent-sync.sh;
  };
  syncExe = "${sync}/bin/agent-sync";
in
{
  imports = [ ./home-file-guard.nix ];
  options.local.claude.settings = lib.mkOption {
    type = lib.types.attrsOf (lib.types.attrsOf lib.types.anything);
    default = { };
    description = "機能ごとの Claude Code の設定。agent-sync が合わせて ~/.claude/settings.json に反映する";
  };
  # 設定 repo を直接指さず、個人スキルと pstack-t3 のカタログを並べた実体のディレクトリを Claude Code に読ませる。
  config.home.file.".claude/skills".source = config.lib.file.mkOutOfStoreSymlink claude_skills;
  # 以前の世代の Home Manager のリンク以外があれば、.bak に退避させずに switch を止める。
  config.homeFileGuard.targets = [ ".claude/skills" ];
  config.home.packages = [ sync ];
  config.home.sessionPath = [ launcher_dir ];
  # JSON が壊れていても switch は止めず、ユーザー設定を保持する。
  config.home.activation.agentSync = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
    if [ -n "''${DRY_RUN_CMD:-}" ]; then
      ${syncExe} --dry-run || true
    else
      ${syncExe} || echo "agent-sync が失敗した。設定 repo の内容を確かめて agent-sync を実行し直す" >&2
    fi
  '';
  config.systemd.user.paths.agent-sync = {
    Unit = {
      Description = "エージェント設定 repo のプロファイル、設定、個人スキルの変更を反映する";
    };
    Path = {
      PathChanged = [
        "${root}/claude/profiles"
        "${root}/claude/settings.json"
        "${root}/codex"
        "${root}/hermes-skills"
        "${root}/shared/skills"
      ];
      Unit = "agent-sync.service";
    };
    Install = {
      WantedBy = [ "default.target" ];
    };
  };
  config.systemd.user.services.agent-sync = {
    Unit = {
      Description = "エージェント設定 repo のプロファイル、設定、個人スキルを反映する";
    };
    Service = {
      Type = "oneshot";
      ExecStart = syncExe;
    };
  };
}
