follow_communities <= { slack, use_ai_agents }
grow_notes <= { web_browsing, memex_sync, obsidian, shell, git, daily_editing, use_ai_agents }
memex <= {
  @hm.unsafe ```nix
    import ./memex.home.nix
  ```,
  private_repos, dotfiles_mode,
  @hm.services.memex.enable = true,
  @hm.services.memex.initializeVault = false
}
memex_sync <= {
  @hm.unsafe ```nix
    import ./memex_sync.home.nix
  ```,
  failure_notify, memex
}
obsidian <= {
  @hm.unsafe ```nix
    import ./obsidian.home.nix
  ```,
  memex
}
read_materials <= {
  @hm.unsafe ```nix
    import ./read_materials.home.nix
  ```,
  quaderno_exchange, use_quaderno_archive, sns_block, use_ai_agents,
  @hm.programs.foliate.enable = true,
  @hm.programs.anki.enable = true,
  @hm.programs.anki.language = "ja_JP"
}
