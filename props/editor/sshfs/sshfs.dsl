direnv_on_sshfs <= { unsafe("direnv_on_sshfs.nix"), direnv, util_linux, sshfs_editing }
sshfs_editing <= {
  unsafe("sshfs_editing.nix"),
  lan_ssh_key,
  nixos.programs.fuse.enable = true,
  pkgs.sshfs in home.home.packages
}
tinymist_on_sshfs <= { unsafe("tinymist_on_sshfs.nix"), util_linux, sshfs_editing, nvim_lsp }
util_linux <= { unsafe("util_linux.nix") }
