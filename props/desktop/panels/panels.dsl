quickshell_hub <= { unsafe("quickshell_hub.nix"), quickshell_hub_base, niri_config }
quickshell_hub_base <= { unsafe("quickshell_hub_base.nix"), niri_config, pipewire, display_layout, terminal_exec }
swaync <= {
  unsafe("swaync.nix"),
  niri_config,
  pkgs.swaynotificationcenter in nixos.environment.systemPackages,
  pkgs.libnotify in nixos.environment.systemPackages
}
vicinae <= {
  unsafe("vicinae.nix"),
  niri_config,
  pkgs.vicinae in nixos.environment.systemPackages
}
waybar <= {
  unsafe("waybar.nix"),
  niri_config,
  pkgs.waybar in nixos.environment.systemPackages,
  pkgs.plemoljp-nf in nixos.fonts.packages
}
