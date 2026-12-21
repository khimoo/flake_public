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
  private_repos = import ../personal/private_repos.nix { home = config.home.homeDirectory; };
  # 社用の deploy key で手で clone するときは、agent_config_repo を書かず、自動の clone をさせない（docs/architecture/wsl.md）。
  url = config.local.owner.agent_config_repo or null;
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
  local.private_repos.agent_links = lib.optional (url != null) {
    inherit url;
    dest = agent_links.root;
  };
  local.secrets.agent_links = lib.optional (url != null) private_repos.github_secret;
}
