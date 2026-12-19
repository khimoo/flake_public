authorize_lan_key <= { unsafe("authorize_lan_key.user.nix") }
connect_ssh <= { unsafe("connect_ssh.nixos.nix") }
connect_ssh_tailnet <= { unsafe("connect_ssh_tailnet.nixos.nix"), connect_ssh, tailscale }
expose_services <= { unsafe("expose_services.user.nix"), ssh_server, authorize_lan_key, tailscale }
find_home_server <= { lan_ssh_key, connect_ssh_tailnet }
lan_ssh_key <= { unsafe("lan_ssh_key.home.nix"), connect_ssh, secrets }
serve_workspace <= {
  unsafe("serve_workspace.user.nix"),
  ssh_server,
  pkgs.rsync in home.home.packages
}
ssh_server <= { unsafe("ssh_server.nixos.nix") }
