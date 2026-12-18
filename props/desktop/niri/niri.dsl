iio_niri <= { unsafe("iio_niri.nix"), swaylock, nixos.services.iio-niri.enable = true }
niri <= {
  unsafe("niri.nix"),
  nixos.programs.niri.enable = true,
  nixos.programs.niri.useNautilus = false,
  pkgs.xwayland-satellite in nixos.environment.systemPackages,
  nixos.security.polkit.enablePkexecWrapper = true,
  nixos.services.oo7.enable = true,
  nixos.services.gnome.gnome-keyring.enable = false,
  nixos.programs.ssh.startAgent = true,
  nixos.security.soteria.enable = true
}
niri_config <= {
  unsafe("niri_config.nix"),
  dotfiles_mode, xkb, niri, terminal_exec,
  pkgs.adwaita-icon-theme in nixos.environment.systemPackages
}
niri_floating_toggle <= { unsafe("niri_floating_toggle.nix"), niri_config }
niri_ng_draft <= { unsafe("niri_ng_draft.nix"), niri_config, ng }
niri_no_animations <= { unsafe("niri_no_animations.nix"), niri_config }
niri_overlay <= { unsafe("niri_overlay.nix"), quickshell_hub_base, niri_config, gui_apps, ng, twindesk, slack }
