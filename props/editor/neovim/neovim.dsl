neovim <= {
  unsafe("neovim.nix"),
  dotfiles_mode,
  home.programs.neovim.enable = true,
  home.programs.neovim.vimAlias = true,
  home.programs.neovim.defaultEditor = false,
  home.programs.neovim.withNodeJs = true,
  home.programs.neovim.withRuby = false,
  home.programs.neovim.withPython3 = false,
  home.programs.neovim.sideloadInitLua = true,
  pkgs.vimPlugins.lazy-nvim in home.programs.neovim.plugins,
  home.home.shellAliases.draft = "nvim \"$(mktemp --suffix=.md)\""
}
nvim_dap <= { unsafe("nvim_dap.nix"), neovim }
nvim_direnv <= { unsafe("nvim_direnv.nix"), neovim, direnv }
nvim_lsp <= { unsafe("nvim_lsp.nix"), neovim }
nvim_render_markdown <= { unsafe("nvim_render_markdown.nix"), neovim }
nvim_rust <= { unsafe("nvim_rust.nix"), neovim }
nvim_rustowl <= { unsafe("nvim_rustowl.nix"), neovim }
nvim_skkeleton <= { unsafe("nvim_skkeleton.nix"), neovim }
nvim_smart_splits <= { unsafe("nvim_smart_splits.nix"), neovim }
nvim_telescope <= { unsafe("nvim_telescope.nix"), neovim }
nvim_treesitter <= { unsafe("nvim_treesitter.nix"), neovim }
