neovim(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./neovim.home.nix
  ```,
  dotfiles_mode(m, u),
  home.programs.neovim.enable(m, u) = true,
  home.programs.neovim.vimAlias(m, u) = true,
  home.programs.neovim.defaultEditor(m, u) = false,
  home.programs.neovim.withNodeJs(m, u) = true,
  home.programs.neovim.withRuby(m, u) = false,
  home.programs.neovim.withPython3(m, u) = false,
  home.programs.neovim.sideloadInitLua(m, u) = true,
  pkgs.vimPlugins.lazy-nvim in home.programs.neovim.plugins(m, u),
  home.home.shellAliases.draft(m, u) = "nvim \"$(mktemp --suffix=.md)\""
}
nvim_dap(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./nvim_dap.home.nix
  ```,
  neovim(m, u)
}
nvim_direnv(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./nvim_direnv.home.nix
  ```,
  neovim(m, u), direnv(m, u)
}
nvim_lsp(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./nvim_lsp.home.nix
  ```,
  neovim(m, u)
}
nvim_render_markdown(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./nvim_render_markdown.home.nix
  ```,
  neovim(m, u)
}
nvim_rust(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./nvim_rust.home.nix
  ```,
  neovim(m, u)
}
nvim_rustowl(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./nvim_rustowl.home.nix
  ```,
  neovim(m, u)
}
nvim_skkeleton(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./nvim_skkeleton.home.nix
  ```,
  neovim(m, u)
}
nvim_smart_splits(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./nvim_smart_splits.home.nix
  ```,
  neovim(m, u)
}
nvim_telescope(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./nvim_telescope.home.nix
  ```,
  neovim(m, u)
}
nvim_treesitter(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./nvim_treesitter.home.nix
  ```,
  neovim(m, u)
}
