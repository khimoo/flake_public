follow_communities(m, u) <= { slack(m, u), use_ai_agents(m, u) }
grow_notes(m, u) <= { web_browsing(m, u), memex_sync(m, u), obsidian(m, u), shell(m, u), git(m, u), daily_editing(m, u), lazygit_neovim(m, u), use_ai_agents(m, u) }
memex(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./memex.home.nix
  ```,
  private_repos(m, u), dotfiles_mode(m, u),
  home.services.memex.enable(m, u) = true,
  home.services.memex.initializeVault(m, u) = false
}
memex_sync(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./memex_sync.home.nix
  ```,
  failure_notify(m, u), memex(m, u)
}
obsidian(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./obsidian.home.nix
  ```,
  memex(m, u)
}
read_materials(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./read_materials.home.nix
  ```,
  quaderno_exchange(m, u), use_quaderno_archive(m, u), sns_block(m), use_ai_agents(m, u),
  home.programs.foliate.enable(m, u) = true,
  home.programs.anki.enable(m, u) = true,
  home.programs.anki.language(m, u) = "ja_JP"
}
