dns_over_tls(m) <= {
  nixos.unsafe(m) ```nix
    import ./dns_over_tls.nixos.nix
  ```
}
network_manager(m) <= {
  nixos.networking.networkmanager.enable(m) = true
}
sns_block(m) <= {
  nixos.networking.extraHosts(m) = ""
}
tcp_bbr(m) <= {
  nixos.unsafe(m) ```nix
    import ./tcp_bbr.nixos.nix
  ```
}
