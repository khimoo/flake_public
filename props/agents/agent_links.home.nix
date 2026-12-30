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
  # 設定と履歴を CLI が書き込むため、~/.claude や ~/.codex 全体はリンクにしない。
  links = {
    ".claude/CLAUDE.md" = "claude/CLAUDE.md";
    ".codex/AGENTS.md" = "shared/AGENTS.md";
    ".agents/skills" = "codex/skills";
    ".codex/rules/base.rules" = "codex/rules/base.rules";
    ".codex/agents" = "codex/agents";
    ".codex/hooks.json" = "codex/hooks.json";
    # Antigravity CLI（agy）が全プロジェクトで読む指示。
    ".gemini/GEMINI.md" = "gemini/GEMINI.md";
  }
  // lib.genAttrs' [ "agents" "commands" "output-styles" "hooks" ] (
    directory: lib.nameValuePair ".claude/${directory}" "claude/${directory}"
  );
in
{
  home.file =
    builtins.mapAttrs (_: source: {
      source = config.lib.file.mkOutOfStoreSymlink "${agent_links.root}/${source}";
    }) links
    // {
      # 設定 repo の external がここを指す。
      ".local/share/agent-upstreams".source = pkgs.agent-upstreams;
    };
}
