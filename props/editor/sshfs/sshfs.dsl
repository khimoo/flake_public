direnv_on_sshfs <= {
  @hm.unsafe ```nix
    import ./direnv_on_sshfs.home.nix
  ```,
  direnv, sshfs_editing
}
sshfs_editing <= {
  lan_ssh_key,
  @system.programs.fuse.enable = true,
  pkgs.sshfs in @hm.home.packages
}
tinymist_on_sshfs <= {
  @hm.unsafe ```nix
    import ./tinymist_on_sshfs.home.nix
  ```,
  sshfs_editing, nvim_lsp
}
