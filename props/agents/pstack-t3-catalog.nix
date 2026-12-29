# 固定版の pstack-t3 の全スキルを、Claude Code（~/.claude/skills の向け先）、Codex（~/.codex/skills）、Antigravity（~/.gemini/config/skills）に1つずつリンクする。
# スキルの一覧は flake の入力から読むので、コンポーネント定義ではなくここで作る（props/agents/t3code_standalone.home.nix が読み込む）。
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
