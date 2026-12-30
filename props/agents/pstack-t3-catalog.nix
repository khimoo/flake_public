{ lib, pkgs, ... }:
let
  catalog = "${pkgs.pstack-t3}/skills";
  names = lib.attrNames (lib.filterAttrs (_: type: type == "directory") (builtins.readDir catalog));
  # agent_sync.nix の claude_skills と同じ場所。
  dirs = [
    ".local/share/agent-skills/claude"
    ".codex/skills"
    ".gemini/config/skills"
  ];
  targets = lib.concatMap (dir: map (name: "${dir}/${name}") names) dirs;
in
{
  home.file = lib.listToAttrs (
    map (target: lib.nameValuePair target { source = "${catalog}/${baseNameOf target}"; }) targets
  );
  # 利用者やエージェントが同じ名前で置いたスキルを .bak に退避させない（home-file-guard.nix、agent_sync が読み込む）。
  homeFileGuard.targets = targets;
}
