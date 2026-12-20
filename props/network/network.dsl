dns_over_tls <= {
  @system.unsafe ```nix
    import ./dns_over_tls.nixos.nix
  ```
}
network_manager <= {
  @system.networking.networkmanager.enable = true
}
sns_block <= {
  @system.networking.extraHosts = ""
}
tcp_bbr <= {
  @system.unsafe ```nix
    import ./tcp_bbr.nixos.nix
  ```
}
