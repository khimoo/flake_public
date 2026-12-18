{
  config,
  lib,
  pkgs,
}:
{
  public =
    { user, owner }:
    let
      root = owner.agent_config_root;
    in
    if lib.hasPrefix "/" root || builtins.elem ".." (lib.splitString "/" root) then
      builtins.throw "agent_links: mutable checkouts must belong to this user's home directory"
    else
      {
        root = "${user.home}/${root}";
      };
  home =
    { agent_links }:
    let
      # 設定と履歴を CLI が書き込むため、~/.claude や ~/.codex 全体はリンクにしない。
      links = {
        ".claude/CLAUDE.md" = "claude/CLAUDE.md";
        ".codex/AGENTS.md" = "shared/AGENTS.md";
        ".agents/skills" = "codex/skills";
        ".codex/rules/base.rules" = "codex/rules/base.rules";
        ".codex/agents" = "codex/agents";
        ".codex/hooks.json" = "codex/hooks.json";
        ".hermes/skills" = "hermes-skills";
        # Antigravity CLI（agy）が全プロジェクトで読む指示。
        ".gemini/GEMINI.md" = "gemini/GEMINI.md";
      }
      // lib.genAttrs' [ "agents" "commands" "output-styles" "hooks" ] (
        directory: lib.nameValuePair ".claude/${directory}" "claude/${directory}"
      );
    in
    {
      home.file = builtins.mapAttrs (_: source: {
        source = config.lib.file.mkOutOfStoreSymlink "${agent_links.root}/${source}";
      }) links;
      # agents-private の english-draft skill が使う cold-reader は、vale が無いと検査を始めずに止まる。
      home.packages = [ pkgs.vale ];
    };
  writes =
    {
      owner,
      agent_links,
      private_repos,
      secrets,
    }:
    let
      # 社用の deploy key で手で clone するときは、agent_config_repo を書かず、自動の clone をさせない（docs/architecture/wsl.md）。
      url = owner.agent_config_repo or null;
    in
    if url == null then
      [ ]
    else
      [
        {
          target = "private_repos";
          value = {
            url = url;
            dest = agent_links.root;
          };
        }
        {
          target = "secrets";
          value = private_repos.github_secret;
        }
      ];
}
