follow_communities <= { slack, use_ai_agents }
grow_notes <= { web_browsing, memex_sync, obsidian, shell, git, daily_editing, use_ai_agents }
memex <= {
  unsafe("memex.home.nix"),
  private_repos, dotfiles_mode,
  home.services.memex.enable = true,
  home.services.memex.initializeVault = false
}
memex_sync <= { unsafe("memex_sync.home.nix"), failure_notify, memex }
obsidian <= { unsafe("obsidian.home.nix"), memex }
read_materials <= {
  unsafe("read_materials.home.nix"),
  quaderno_exchange, use_quaderno_archive, sns_block, use_ai_agents,
  home.programs.foliate.enable = true,
  home.programs.anki.enable = true,
  home.programs.anki.language = "ja_JP"
}
