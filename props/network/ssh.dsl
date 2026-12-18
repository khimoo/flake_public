authorize_lan_key <= { unsafe("authorize_lan_key.nix") }
connect_ssh <= { unsafe("connect_ssh.nix") }
connect_ssh_tailnet <= { unsafe("connect_ssh_tailnet.nix"), connect_ssh, tailscale }
expose_services <= { unsafe("expose_services.nix"), ssh_server, authorize_lan_key, tailscale }
find_home_server <= { unsafe("find_home_server.nix"), lan_ssh_key, connect_ssh_tailnet }
lan_ssh_key <= { unsafe("lan_ssh_key.nix"), connect_ssh, secrets }
serve_workspace <= {
  unsafe("serve_workspace.nix"),
  ssh_server,
  pkgs.rsync in home.home.packages
}
ssh_server <= { unsafe("ssh_server.nix") }
