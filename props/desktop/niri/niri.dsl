iio_niri <= {
  @hm.unsafe ```nix
    import ./iio_niri.home.nix
  ```,
  @system.unsafe ```nix
    import ./iio_niri.nixos.nix
  ```,
  swaylock,
  @system.services.iio-niri.enable = true
}
niri <= {
  @system.unsafe ```nix
    import ./niri.nixos.nix
  ```,
  @system.programs.niri.enable = true,
  @system.programs.niri.useNautilus = false,
  pkgs.xwayland-satellite in @system.environment.systemPackages,
  @system.security.polkit.enablePkexecWrapper = true,
  @system.services.oo7.enable = true,
  @system.services.gnome.gnome-keyring.enable = false,
  @system.programs.ssh.startAgent = true,
  @system.security.soteria.enable = true
}
niri_config <= {
  @hm.unsafe ```nix
    import ./niri_config.home.nix
  ```,
  dotfiles_mode, niri, terminal_exec,
  pkgs.adwaita-icon-theme in @system.environment.systemPackages
}
niri_floating_toggle <= {
  @hm.unsafe ```nix
    import ./niri_floating_toggle.home.nix
  ```,
  @system.unsafe ```nix
    import ./niri_floating_toggle.nixos.nix
  ```,
  niri_config
}
niri_ng_draft <= {
  @hm.unsafe ```nix
    import ./niri_ng_draft.home.nix
  ```,
  niri_config, ng
}
niri_no_animations <= {
  @hm.unsafe ```nix
    import ./niri_no_animations.home.nix
  ```,
  niri_config
}
niri_overlay <= {
  @hm.unsafe ```nix
    import ./niri_overlay.home.nix
  ```,
  @system.unsafe ```nix
    import ./niri_overlay.nixos.nix
  ```,
  quickshell_hub_base, niri_config, gui_apps, ng, twindesk, slack
}
