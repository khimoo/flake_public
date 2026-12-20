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
direnv <= {
  @hm.unsafe ```nix
    import ./direnv.home.nix
  ```
}
dotfiles_mode <= {
  @hm.unsafe ```nix
    import ./dotfiles_mode.home.nix
  ```
}
gui_edit_on_home_server <= { gui_editing, program_on_home_server, ng_remote }
gui_editing <= {
  @hm.unsafe ```nix
    import ./gui_editing.home.nix
  ```,
  ng
}
ng <= {
  @hm.unsafe ```nix
    import ./ng.home.nix
  ```,
  gui_apps, neovim, japanese_input,
  pkgs.wl-clipboard in @hm.home.packages,
  pkgs.xclip in @hm.home.packages
}
ng_remote <= {
  @hm.unsafe ```nix
    import ./ng_remote.home.nix
  ```,
  ng, find_home_server, sshfs_editing
}
