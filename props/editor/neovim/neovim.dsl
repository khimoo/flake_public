neovim <= {
  unsafe("neovim.home.nix"),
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
nvim_dap <= { unsafe("nvim_dap.home.nix"), neovim }
nvim_direnv <= { unsafe("nvim_direnv.home.nix"), neovim, direnv }
nvim_lsp <= { unsafe("nvim_lsp.home.nix"), neovim }
nvim_render_markdown <= { unsafe("nvim_render_markdown.home.nix"), neovim }
nvim_rust <= { unsafe("nvim_rust.home.nix"), neovim }
nvim_rustowl <= { unsafe("nvim_rustowl.home.nix"), neovim, assume("x86_64_linux") }
nvim_skkeleton <= { unsafe("nvim_skkeleton.home.nix"), neovim }
nvim_smart_splits <= { unsafe("nvim_smart_splits.home.nix"), neovim }
nvim_telescope <= { unsafe("nvim_telescope.home.nix"), neovim }
nvim_treesitter <= { unsafe("nvim_treesitter.home.nix"), neovim }
