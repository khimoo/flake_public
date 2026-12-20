authorize_lan_key <= {
  system.unsafe ```nix
    import ../for-accounts.nix "authorize_lan_key" ./authorize_lan_key.user.nix
  ```
}
connect_ssh <= {
  system.unsafe ```nix
    import ./connect_ssh.nixos.nix
  ```
}
connect_ssh_tailnet <= {
  system.local.connect_ssh.tailnet = true,
  connect_ssh, tailscale
}
expose_services <= {
  account.linger = true,
  ssh_server, authorize_lan_key, tailscale
}
find_home_server <= { lan_ssh_key, connect_ssh_tailnet }
lan_ssh_key <= {
  hm.unsafe ```nix
    import ./lan_ssh_key.home.nix
  ```,
  connect_ssh, secrets
}
serve_workspace <= {
  system.unsafe ```nix
    import ../for-accounts.nix "serve_workspace" ./serve_workspace.user.nix
  ```,
  ssh_server,
  pkgs.rsync in hm.home.packages
}
ssh_server <= {
  system.unsafe ```nix
    import ./ssh_server.nixos.nix
  ```
}
