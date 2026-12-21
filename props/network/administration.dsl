passwordless_administration(m) <= {
  nixos.security.sudo.wheelNeedsPassword(m) = false,
  "@wheel" in nixos.nix.settings.trusted-users(m)
}
