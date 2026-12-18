audio_controls <= { unsafe("audio_controls.nix"), pipewire, niri_config }
blueman_applet <= {
  unsafe("blueman_applet.nix"),
  bluetooth, niri_config,
  nixos.services.blueman.enable = true
}
cosmic_files <= { unsafe("cosmic_files.nix"), gui_apps }
desktop <= {
  unsafe("desktop.nix"),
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
  pkgs.gparted in nixos.environment.systemPackages
}
desktop_appearance <= {
  unsafe("desktop_appearance.nix"),
  gui,
  home.dconf.enable = true,
  home.gtk.enable = true,
  home.gtk.colorScheme = "dark"
}
display_layout <= { unsafe("display_layout.nix"), dotfiles_mode, home.dconf.enable = true }
greetd <= {
  unsafe("greetd.nix"),
  xkb, niri,
  nixos.services.greetd.enable = true,
  nixos.services.greetd.useTextGreeter = true,
  nixos.console.useXkbConfig = true
}
nm_applet <= {
  unsafe("nm_applet.nix"),
  network_manager, niri_config,
  pkgs.networkmanagerapplet in nixos.environment.systemPackages
}
restore_desktop_session <= { unsafe("restore_desktop_session.nix"), niri }
stay_awake <= { unsafe("stay_awake.nix"), swayidle }
swaybg <= {
  unsafe("swaybg.nix"),
  niri_config,
  pkgs.swaybg in nixos.environment.systemPackages
}
swayidle <= { unsafe("swayidle.nix"), swaylock }
swaylock <= {
  unsafe("swaylock.nix"),
  niri_config,
  pkgs.swaylock in nixos.environment.systemPackages
}
terminal_exec <= {
  unsafe("terminal_exec.nix"),
  nixos.xdg.terminal-exec.enable = true,
  pkgs.kitty in nixos.environment.systemPackages
}
