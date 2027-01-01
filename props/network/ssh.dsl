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
  # 公開鍵を入れるのは持ち主のアカウント（personal_files）。
  nixos.services.openssh.enable(m) = true,
  nixos.services.openssh.openFirewall(m) = true,
  nixos.services.openssh.settings.PasswordAuthentication(m) = false,
  nixos.services.openssh.settings.KbdInteractiveAuthentication(m) = false,
  nixos.services.openssh.settings.PermitRootLogin(m) = "no",
  # mDNS で <ホスト名>.local を知らせる。
  nixos.services.avahi.settings.publish.disable-publishing(m) = false,
  nixos.services.avahi.settings.publish.publish-addresses(m) = true,
  nixos.services.avahi.settings.publish.publish-domain(m) = true,
  nixos.services.avahi.settings.publish.publish-workstation(m) = true
}
