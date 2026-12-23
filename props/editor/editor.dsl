daily_editing(m, u) <= {
  neovim(m, u),
  nvim_direnv(m, u),
  nvim_dap(m, u),
  nvim_lsp(m, u),
  nvim_render_markdown(m, u),
  nvim_rust(m, u),
  nvim_skkeleton(m, u),
  nvim_smart_splits(m, u),
  nvim_telescope(m, u),
  nvim_treesitter(m, u),
  nvim_rustowl(m, u)
}
direnv(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./direnv.home.nix
  ```
}
dotfiles_mode(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./dotfiles_mode.home.nix
  ```
}
gui_edit_on_home_server(m, u) <= { gui_editing(m, u), program_on_home_server(m, u), ng_remote(m, u) }
gui_editing(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./gui_editing.home.nix
  ```,
  ng(m, u)
}
ng(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./ng.home.nix
  ```,
  gui_apps(m, u), neovim(m, u), japanese_input(m, u),
  pkgs.wl-clipboard in home.home.packages(m, u),
  pkgs.xclip in home.home.packages(m, u),
  home.home.shellAliases.draft(m, u) = "ng +Draft"
}
ng_remote(m, u) <= {
  serve_workspace(service_host(workspace), service_user(workspace)),
  ssh_route(m, u, service_host(workspace), service_user(workspace)),
  home.unsafe(m, u, service_host(workspace)) ```nix
    import ./ng_remote.home.nix
  ```,
  ng(m, u), sshfs_editing(m, u)
}
