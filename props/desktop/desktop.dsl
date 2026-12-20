audio_controls <= {
  @hm.unsafe ```nix
    import ./audio_controls.home.nix
  ```,
  @system.unsafe ```nix
    import ./audio_controls.nixos.nix
  ```,
  pipewire, niri_config
}
blueman_applet <= {
  @hm.unsafe ```nix
    import ./blueman_applet.home.nix
  ```,
  bluetooth, niri_config,
  @system.services.blueman.enable = true
}
cosmic_files <= {
  @hm.unsafe ```nix
    import ./cosmic_files.home.nix
  ```,
  gui_apps
}
desktop <= {
  desktop_system,
  cosmic_files,
  niri_config,
  niri_overlay,
  swaylock,
  swayidle,
  nm_applet,
  blueman_applet,
  audio_controls,
  swaybg,
  display_layout,
  desktop_appearance
}
desktop_appearance <= {
  @hm.unsafe ```nix
    import ./desktop_appearance.home.nix
  ```,
  gui,
  @hm.dconf.enable = true,
  @hm.gtk.enable = true,
  @hm.gtk.colorScheme = "dark"
}
desktop_system <= {
  @system.unsafe ```nix
    import ./desktop.nixos.nix
  ```,
  system_fonts,
  greetd,
  keyd,
  pkgs.gparted in @system.environment.systemPackages
}
display_layout <= {
  @hm.unsafe ```nix
    import ./display_layout.home.nix
  ```,
  @system.unsafe ```nix
    import ./display_layout.nixos.nix
  ```,
  dotfiles_mode,
  @hm.dconf.enable = true
}
greetd <= {
  @system.unsafe ```nix
    import ./greetd.nixos.nix
  ```,
  niri,
  @system.services.greetd.enable = true,
  @system.services.greetd.useTextGreeter = true,
  @system.console.useXkbConfig = true
}
nm_applet <= {
  @hm.unsafe ```nix
    import ./nm_applet.home.nix
  ```,
  network_manager, niri_config,
  pkgs.networkmanagerapplet in @system.environment.systemPackages
}
personal_desktop <= {
  gui,
  japanese_input,
  desktop,
  twindesk
}
restore_desktop_session <= {
  @hm.unsafe ```nix
    import ./restore_desktop_session.home.nix
  ```,
  niri
}
stay_awake <= {
  @system.unsafe ```nix
    import ./stay_awake.nixos.nix
  ```,
  swayidle
}
swaybg <= {
  @hm.unsafe ```nix
    import ./swaybg.home.nix
  ```,
  niri_config,
  pkgs.swaybg in @system.environment.systemPackages
}
swayidle <= {
  @system.unsafe ```nix
    import ./swayidle.nixos.nix
  ```,
  swaylock
}
swaylock <= {
  @hm.unsafe ```nix
    import ./swaylock.home.nix
  ```,
  @system.unsafe ```nix
    import ./swaylock.nixos.nix
  ```,
  niri_config,
  pkgs.swaylock in @system.environment.systemPackages
}
terminal_exec <= {
  @system.unsafe ```nix
    import ./terminal_exec.nixos.nix
  ```,
  @system.xdg.terminal-exec.enable = true,
  pkgs.kitty in @system.environment.systemPackages
}
