quickshell_hub(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./quickshell_hub.home.nix
  ```,
  nixos.unsafe(m) ```nix
    import ./quickshell_hub.nixos.nix
  ```,
  quickshell_hub_base(m, u), niri_config(m, u)
}
quickshell_hub_base(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./quickshell_hub_base.home.nix
  ```,
  nixos.unsafe(m) ```nix
    import ./quickshell_hub_base.nixos.nix
  ```,
  niri_config(m, u), pipewire(m), display_layout(m, u), terminal_exec(m)
}
swaync(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./swaync.home.nix
  ```,
  nixos.unsafe(m) ```nix
    import ./swaync.nixos.nix
  ```,
  niri_config(m, u),
  pkgs.swaynotificationcenter in nixos.environment.systemPackages(m),
  pkgs.libnotify in nixos.environment.systemPackages(m)
}
vicinae(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./vicinae.home.nix
  ```,
  nixos.unsafe(m) ```nix
    import ./vicinae.nixos.nix
  ```,
  niri_config(m, u),
  pkgs.vicinae in nixos.environment.systemPackages(m)
}
waybar(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./waybar.home.nix
  ```,
  nixos.unsafe(m) ```nix
    import ./waybar.nixos.nix
  ```,
  niri_config(m, u),
  pkgs.waybar in nixos.environment.systemPackages(m),
  pkgs.plemoljp-nf in nixos.fonts.packages(m)
}
