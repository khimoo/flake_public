tailnet_gate(m) <= {
  nixos.unsafe(m) ```nix
    import ./tailnet_gate.nixos.nix
  ```,
  tailscale(m),
  nixos.services.caddy.enable(m) = true,
  nixos.services.caddy.openFirewall(m) = false
}
tailscale(m) <= {
  nixos.services.tailscale.enable(m) = true,
  nixos.services.tailscale.openFirewall(m) = true
}
