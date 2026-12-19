tailnet_gate <= {
  unsafe("tailnet_gate.nixos.nix"),
  tailnet_web, tailscale,
  nixos.services.caddy.enable = true,
  nixos.services.caddy.openFirewall = false
}
tailnet_web <= { }
tailscale <= {
  nixos.services.tailscale.enable = true,
  nixos.services.tailscale.openFirewall = true
}
