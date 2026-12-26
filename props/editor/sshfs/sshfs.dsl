direnv_on_sshfs(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./direnv_on_sshfs.home.nix
  ```,
  direnv(m, u), sshfs_editing(m, u)
}
sshfs_editing(m, u) <= {
  lan_ssh_key(m, u),
  nixos.programs.fuse.enable(m) = true,
  pkgs.sshfs in home.home.packages(m, u)
}
tinymist_on_sshfs(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./tinymist_on_sshfs.home.nix
  ```,
  sshfs_editing(m, u), neovim(m, u), nvim_lsp(m, u)
}
