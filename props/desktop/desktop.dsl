audio_controls <= { unsafe("audio_controls.home.nix"), unsafe("audio_controls.nixos.nix"), pipewire, niri_config, assume("nixos_system") }
blueman_applet <= {
  unsafe("blueman_applet.home.nix"),
  bluetooth, niri_config,
  nixos.services.blueman.enable = true,
  assume("nixos_system")
}
cosmic_files <= { unsafe("cosmic_files.home.nix"), gui_apps }
desktop <= {
  unsafe("desktop.nixos.nix"), system_fonts,
  greetd,
  cosmic_files,
  keyd,
  niri_config,
  niri_overlay,
  swaylock,
  swayidle,
  nm_applet,
  blueman_applet,
  audio_controls,
  swaybg,
  display_layout,
  desktop_appearance,
  pkgs.gparted in nixos.environment.systemPackages,
  assume("nixos_system")
}
desktop_appearance <= {
  unsafe("desktop_appearance.home.nix"),
  gui,
  home.dconf.enable = true,
  home.gtk.enable = true,
  home.gtk.colorScheme = "dark",
  assume("linux")
}
display_layout <= { unsafe("display_layout.home.nix"), unsafe("display_layout.nixos.nix"), dotfiles_mode, home.dconf.enable = true, assume("nixos_system") }
greetd <= {
  unsafe("greetd.nixos.nix"),
  xkb, niri,
  nixos.services.greetd.enable = true,
  nixos.services.greetd.useTextGreeter = true,
  nixos.console.useXkbConfig = true,
  assume("nixos_system")
}
nm_applet <= {
  unsafe("nm_applet.home.nix"),
  network_manager, niri_config,
  pkgs.networkmanagerapplet in nixos.environment.systemPackages,
  assume("nixos_system")
}
restore_desktop_session <= { unsafe("restore_desktop_session.home.nix"), niri, assume("nixos_system") }
stay_awake <= { unsafe("stay_awake.nixos.nix"), swayidle }
swaybg <= {
  unsafe("swaybg.home.nix"),
  niri_config,
  pkgs.swaybg in nixos.environment.systemPackages,
  assume("nixos_system")
}
swayidle <= { unsafe("swayidle.nixos.nix"), swaylock, assume("nixos_system") }
swaylock <= {
  unsafe("swaylock.home.nix"), unsafe("swaylock.nixos.nix"),
  niri_config,
  pkgs.swaylock in nixos.environment.systemPackages,
  assume("nixos_system")
}
terminal_exec <= {
  unsafe("terminal_exec.nixos.nix"),
  nixos.xdg.terminal-exec.enable = true,
  pkgs.kitty in nixos.environment.systemPackages,
  assume("nixos_system")
}
