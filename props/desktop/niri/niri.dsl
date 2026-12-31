iio_niri(m, u) <= {
  home.unsafe(m, u, internal_output(m)) ```nix
    import ./iio_niri.home.nix
  ```,
  nixos.unsafe(m, internal_output(m)) ```nix
    import ./iio_niri.nixos.nix
  ```,
  niri_config(m, u), swaylock(m, u),
  nixos.services.iio-niri.enable(m) = true
}
niri(m) <= {
  nixos.unsafe(m) ```nix
    import ./niri.nixos.nix
  ```,
  nixos.programs.niri.enable(m) = true,
  nixos.programs.niri.useNautilus(m) = false,
  pkgs.xwayland-satellite in nixos.environment.systemPackages(m),
  nixos.security.polkit.enablePkexecWrapper(m) = true,
  nixos.services.oo7.enable(m) = true,
  nixos.services.gnome.gnome-keyring.enable(m) = false,
  nixos.programs.ssh.startAgent(m) = true,
  nixos.security.soteria.enable(m) = true
}
niri_config(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./niri_config.home.nix
  ```,
  dotfiles_mode(m, u), niri(m), terminal_exec(m),
  pkgs.adwaita-icon-theme in nixos.environment.systemPackages(m)
}
niri_capture(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./niri_capture.home.nix
  ```,
  niri_config(m, u), pipewire(m)
}
niri_draft(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./niri_draft.home.nix
  ```,
  niri_config(m, u), ng(m, u)
}
niri_floating_toggle(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./niri_floating_toggle.home.nix
  ```,
  nixos.unsafe(m) ```nix
    import ./niri_floating_toggle.nixos.nix
  ```,
  niri_config(m, u)
}
niri_japanese_input(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./niri_japanese_input.home.nix
  ```,
  niri_config(m, u), japanese_input(m, u)
}
niri_ng_draft(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./niri_ng_draft.home.nix
  ```,
  niri_config(m, u), ng(m, u)
}
niri_no_animations(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./niri_no_animations.home.nix
  ```,
  niri_config(m, u)
}
niri_overlay(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./niri_overlay.home.nix
  ```,
  nixos.unsafe(m) ```nix
    import ./niri_overlay.nixos.nix
  ```,
  quickshell_hub_base(m, u), niri_config(m, u), gui_apps(m, u), ng(m, u), twindesk(m, u), slack(m, u)
}
niri_tablet_output(m, u) <= {
  home.unsafe(m, u, tablet_output(m)) ```nix
    import ./niri_tablet_output.home.nix
  ```,
  niri_config(m, u)
}
