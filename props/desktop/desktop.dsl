audio_controls(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./audio_controls.home.nix
  ```,
  nixos.unsafe(m) ```nix
    import ./audio_controls.nixos.nix
  ```,
  pipewire(m), niri_config(m, u)
}
blueman_applet(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./blueman_applet.home.nix
  ```,
  bluetooth(m), niri_config(m, u),
  nixos.services.blueman.enable(m) = true
}
cosmic_files(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./cosmic_files.home.nix
  ```,
  gui_apps(m, u)
}
desktop(m, u) <= {
  desktop_system(m),
  cosmic_files(m, u),
  niri_config(m, u),
  niri_capture(m, u),
  niri_draft(m, u),
  niri_overlay(m, u),
  swaylock(m, u),
  swayidle(m, u),
  nm_applet(m, u),
  blueman_applet(m, u),
  audio_controls(m, u),
  swaybg(m, u),
  display_layout(m, u),
  desktop_appearance(m, u)
}
desktop_appearance(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./desktop_appearance.home.nix
  ```,
  gui(m, u),
  home.dconf.enable(m, u) = true,
  home.gtk.enable(m, u) = true,
  home.gtk.colorScheme(m, u) = "dark"
}
desktop_system(m) <= {
  nixos.unsafe(m) ```nix
    import ./desktop.nixos.nix
  ```,
  system_fonts(m),
  greetd(m),
  keyd(m),
  pkgs.gparted in nixos.environment.systemPackages(m)
}
display_layout(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./display_layout.home.nix
  ```,
  nixos.unsafe(m) ```nix
    import ./display_layout.nixos.nix
  ```,
  dotfiles_mode(m, u),
  home.dconf.enable(m, u) = true
}
greetd(m) <= {
  nixos.unsafe(m) ```nix
    import ./greetd.nixos.nix
  ```,
  niri(m),
  nixos.services.greetd.enable(m) = true,
  nixos.services.greetd.useTextGreeter(m) = true,
  nixos.console.useXkbConfig(m) = true
}
nm_applet(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./nm_applet.home.nix
  ```,
  network_manager(m), niri_config(m, u),
  pkgs.networkmanagerapplet in nixos.environment.systemPackages(m)
}
personal_desktop(m, u) <= {
  gui(m, u),
  japanese_input(m, u),
  desktop(m, u),
  niri_japanese_input(m, u),
  twindesk(m, u)
}
restore_desktop_session(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./restore_desktop_session.home.nix
  ```,
  niri(m)
}
stay_awake(m, u) <= {
  nixos.unsafe(m) ```nix
    import ./stay_awake.nixos.nix
  ```,
  swayidle(m, u)
}
swaybg(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./swaybg.home.nix
  ```,
  niri_config(m, u),
  pkgs.swaybg in nixos.environment.systemPackages(m)
}
swayidle(m, u) <= {
  nixos.unsafe(m) ```nix
    import ./swayidle.nixos.nix
  ```,
  swaylock(m, u)
}
swaylock(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./swaylock.home.nix
  ```,
  nixos.unsafe(m) ```nix
    import ./swaylock.nixos.nix
  ```,
  niri_config(m, u),
  pkgs.swaylock in nixos.environment.systemPackages(m)
}
terminal_exec(m) <= {
  nixos.unsafe(m) ```nix
    import ./terminal_exec.nixos.nix
  ```,
  nixos.xdg.terminal-exec.enable(m) = true,
  pkgs.kitty in nixos.environment.systemPackages(m)
}
