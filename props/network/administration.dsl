passwordless_administration <= {
  @system.security.sudo.wheelNeedsPassword = false,
  "@wheel" in @system.nix.settings.trusted-users
}
