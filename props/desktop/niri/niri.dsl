iio_niri <= { unsafe("iio_niri.home.nix"), unsafe("iio_niri.nixos.nix"), swaylock, nixos.services.iio-niri.enable = true, assume("nixos_system"), assume("has_orientation_sensor") }
niri <= {
  unsafe("niri.nixos.nix"),
  nixos.programs.niri.enable = true,
  nixos.programs.niri.useNautilus = false,
  pkgs.xwayland-satellite in nixos.environment.systemPackages,
  nixos.security.polkit.enablePkexecWrapper = true,
  nixos.services.oo7.enable = true,
  nixos.services.gnome.gnome-keyring.enable = false,
  nixos.programs.ssh.startAgent = true,
  nixos.security.soteria.enable = true,
  assume("nixos_system")
}
niri_config <= {
  unsafe("niri_config.home.nix"),
  dotfiles_mode, xkb, niri, terminal_exec,
  pkgs.adwaita-icon-theme in nixos.environment.systemPackages,
  assume("nixos_system")
}
niri_floating_toggle <= { unsafe("niri_floating_toggle.home.nix"), unsafe("niri_floating_toggle.nixos.nix"), niri_config, assume("nixos_system") }
niri_ng_draft <= { unsafe("niri_ng_draft.home.nix"), niri_config, ng, assume("nixos_system") }
niri_no_animations <= { unsafe("niri_no_animations.home.nix"), niri_config, assume("nixos_system") }
niri_overlay <= { unsafe("niri_overlay.home.nix"), unsafe("niri_overlay.nixos.nix"), quickshell_hub_base, niri_config, gui_apps, ng, twindesk, slack, assume("nixos_system") }
