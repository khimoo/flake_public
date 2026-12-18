checkout <= { unsafe("checkout.nix") }
daily_editing <= {
  neovim,
  nvim_direnv,
  nvim_dap,
  nvim_lsp,
  nvim_render_markdown,
  nvim_rust,
  nvim_skkeleton,
  nvim_smart_splits,
  nvim_telescope,
  nvim_treesitter,
  nvim_rustowl
}
direnv <= { unsafe("direnv.nix") }
dotfiles_mode <= { unsafe("dotfiles_mode.nix"), checkout }
gui_edit_on_home_server <= { gui_editing, program_on_home_server, ng_remote }
gui_editing <= { unsafe("gui_editing.nix"), ng }
ng <= {
  unsafe("ng.nix"),
  gui_apps, neovim, japanese_input,
  pkgs.wl-clipboard in home.home.packages,
  pkgs.xclip in home.home.packages
}
ng_remote <= { unsafe("ng_remote.nix"), ng, find_home_server, sshfs_editing }
