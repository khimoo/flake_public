quickshell_hub <= {
  @hm.unsafe ```nix
    import ./quickshell_hub.home.nix
  ```,
  @system.unsafe ```nix
    import ./quickshell_hub.nixos.nix
  ```,
  quickshell_hub_base, niri_config
}
quickshell_hub_base <= {
  @hm.unsafe ```nix
    import ./quickshell_hub_base.home.nix
  ```,
  @system.unsafe ```nix
    import ./quickshell_hub_base.nixos.nix
  ```,
  niri_config, pipewire, display_layout, terminal_exec
}
swaync <= {
  @hm.unsafe ```nix
    import ./swaync.home.nix
  ```,
  @system.unsafe ```nix
    import ./swaync.nixos.nix
  ```,
  niri_config,
  pkgs.swaynotificationcenter in @system.environment.systemPackages,
  pkgs.libnotify in @system.environment.systemPackages
}
vicinae <= {
  @hm.unsafe ```nix
    import ./vicinae.home.nix
  ```,
  @system.unsafe ```nix
    import ./vicinae.nixos.nix
  ```,
  niri_config,
  pkgs.vicinae in @system.environment.systemPackages
}
waybar <= {
  @hm.unsafe ```nix
    import ./waybar.home.nix
  ```,
  @system.unsafe ```nix
    import ./waybar.nixos.nix
  ```,
  niri_config,
  pkgs.waybar in @system.environment.systemPackages,
  pkgs.plemoljp-nf in @system.fonts.packages
}
