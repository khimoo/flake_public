tailnet_gate <= {
  @system.unsafe ```nix
    import ./tailnet_gate.nixos.nix
  ```,
  tailscale,
  @system.services.caddy.enable = true,
  @system.services.caddy.openFirewall = false
}
tailscale <= {
  @system.services.tailscale.enable = true,
  @system.services.tailscale.openFirewall = true
}
