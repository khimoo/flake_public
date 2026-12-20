compressed_swap <= {
  @system.zramSwap.enable = true,
  @system.zramSwap.memoryPercent = 100,
  @system.unsafe ```nix
    import ./compressed_swap.nixos.nix
  ```
}
hibernate <= {
  @system.unsafe ```nix
    import ./hibernate.nixos.nix
  ```
}
suspend_then_hibernate <= {
  @system.services.logind.settings.Login.HandleLidSwitch = "suspend-then-hibernate",
  @system.services.logind.settings.Login.HandleLidSwitchDocked = "suspend",
  @system.services.logind.settings.Login.HandleLidSwitchExternalPower = "ignore",
  @system.systemd.sleep.settings.Sleep.HibernateDelaySec = "10m",
  hibernate
}
thermal_management <= {
  @system.services.thermald.enable = true
}
