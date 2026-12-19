direnv_on_sshfs <= { unsafe("direnv_on_sshfs.home.nix"), direnv, util_linux, sshfs_editing }
sshfs_editing <= {
  lan_ssh_key,
  nixos.programs.fuse.enable = true,
  pkgs.sshfs in home.home.packages
}
tinymist_on_sshfs <= { unsafe("tinymist_on_sshfs.home.nix"), util_linux, sshfs_editing, nvim_lsp }
util_linux <= { }
