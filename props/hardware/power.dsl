compressed_swap(m) <= {
  nixos.zramSwap.enable(m) = true,
  nixos.zramSwap.memoryPercent(m) = 100,
  nixos.unsafe(m) ```nix
    import ./compressed_swap.nixos.nix
  ```
}
hibernate(m) <= {
  nixos.unsafe(m) ```nix
    import ./hibernate.nixos.nix
  ```
}
suspend_then_hibernate(m) <= {
  nixos.services.logind.settings.Login.HandleLidSwitch(m) = "suspend-then-hibernate",
  nixos.services.logind.settings.Login.HandleLidSwitchDocked(m) = "suspend",
  nixos.services.logind.settings.Login.HandleLidSwitchExternalPower(m) = "ignore",
  nixos.systemd.sleep.settings.Sleep.HibernateDelaySec(m) = "10m",
  hibernate(m)
}
thermal_management(m) <= {
  nixos.services.thermald.enable(m) = true
}
