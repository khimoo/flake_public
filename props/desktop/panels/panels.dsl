quickshell_hub <= { unsafe("quickshell_hub.home.nix"), unsafe("quickshell_hub.nixos.nix"), quickshell_hub_base, niri_config, assume("nixos_system") }
quickshell_hub_base <= { unsafe("quickshell_hub_base.home.nix"), unsafe("quickshell_hub_base.nixos.nix"), niri_config, pipewire, display_layout, terminal_exec, assume("nixos_system") }
swaync <= {
  unsafe("swaync.home.nix"), unsafe("swaync.nixos.nix"),
  niri_config,
  pkgs.swaynotificationcenter in nixos.environment.systemPackages,
  pkgs.libnotify in nixos.environment.systemPackages,
  assume("nixos_system")
}
vicinae <= {
  unsafe("vicinae.home.nix"), unsafe("vicinae.nixos.nix"),
  niri_config,
  pkgs.vicinae in nixos.environment.systemPackages,
  assume("nixos_system")
}
waybar <= {
  unsafe("waybar.home.nix"), unsafe("waybar.nixos.nix"),
  niri_config,
  pkgs.waybar in nixos.environment.systemPackages,
  pkgs.plemoljp-nf in nixos.fonts.packages,
  assume("nixos_system")
}
