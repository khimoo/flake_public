tailnet_gate <= {
  unsafe("tailnet_gate.nix"),
  tailnet_web, tailscale,
  nixos.services.caddy.enable = true,
  nixos.services.caddy.openFirewall = false
}
tailnet_web <= { unsafe("tailnet_web.nix") }
tailscale <= {
  unsafe("tailscale.nix"),
  nixos.services.tailscale.enable = true,
  nixos.services.tailscale.openFirewall = true
}
