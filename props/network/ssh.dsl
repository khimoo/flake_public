authorize_lan_key(m, u) <= {
  nixos.unsafe(m, u) ```nix
    import ./authorize_lan_key.user.nix
  ```
}
expose_services(m, u) <= {
  account.linger(m, u) = true,
  ssh_server(m),
  authorize_lan_key(m, u),
  tailscale(m)
}
lan_ssh_key(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./lan_ssh_key.home.nix
  ```,
  secrets(m, u)
}
serve_workspace(m, u) <= {
  expose_services(m, u),
  u in nixos.nix.settings.trusted-users(m),
  pkgs.rsync in home.home.packages(m, u)
}
ssh_host(client, server, su) <= {
  ssh_server(server),
  authorize_lan_key(server, su),
  nixos.unsafe(client, server, su) ```nix
    import ./ssh_host.nixos.nix
  ```
}
ssh_host_tailnet(client, server, su) <= {
  ssh_host(client, server, su),
  tailscale(client),
  tailscale(server),
  nixos.unsafe(client, server, su) ```nix
    import ./ssh_host_tailnet.nixos.nix
  ```
}
ssh_route(client, cu, server, su) <= {
  ssh_host_tailnet(client, server, su),
  lan_ssh_key(client, cu)
}
ssh_server(m) <= {
  nixos.unsafe(m) ```nix
    import ./ssh_server.nixos.nix
  ```
}
