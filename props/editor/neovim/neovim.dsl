neovim <= {
  @hm.unsafe ```nix
    import ./neovim.home.nix
  ```,
  dotfiles_mode,
  @hm.programs.neovim.enable = true,
  @hm.programs.neovim.vimAlias = true,
  @hm.programs.neovim.defaultEditor = false,
  @hm.programs.neovim.withNodeJs = true,
  @hm.programs.neovim.withRuby = false,
  @hm.programs.neovim.withPython3 = false,
  @hm.programs.neovim.sideloadInitLua = true,
  pkgs.vimPlugins.lazy-nvim in @hm.programs.neovim.plugins,
  @hm.home.shellAliases.draft = "nvim \"$(mktemp --suffix=.md)\""
}
nvim_dap <= {
  @hm.unsafe ```nix
    import ./nvim_dap.home.nix
  ```,
  neovim
}
nvim_direnv <= {
  @hm.unsafe ```nix
    import ./nvim_direnv.home.nix
  ```,
  neovim, direnv
}
nvim_lsp <= {
  @hm.unsafe ```nix
    import ./nvim_lsp.home.nix
  ```,
  neovim
}
nvim_render_markdown <= {
  @hm.unsafe ```nix
    import ./nvim_render_markdown.home.nix
  ```,
  neovim
}
nvim_rust <= {
  @hm.unsafe ```nix
    import ./nvim_rust.home.nix
  ```,
  neovim
}
nvim_rustowl <= {
  @hm.unsafe ```nix
    import ./nvim_rustowl.home.nix
  ```,
  neovim
}
nvim_skkeleton <= {
  @hm.unsafe ```nix
    import ./nvim_skkeleton.home.nix
  ```,
  neovim
}
nvim_smart_splits <= {
  @hm.unsafe ```nix
    import ./nvim_smart_splits.home.nix
  ```,
  neovim
}
nvim_telescope <= {
  @hm.unsafe ```nix
    import ./nvim_telescope.home.nix
  ```,
  neovim
}
nvim_treesitter <= {
  @hm.unsafe ```nix
    import ./nvim_treesitter.home.nix
  ```,
  neovim
}
