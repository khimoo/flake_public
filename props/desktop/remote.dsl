serve_remote_desktop <= {
  expose_services,
  pkgs.waypipe in @hm.home.packages,
  pkgs.xwayland-satellite in @hm.home.packages
}
use_remote_desktop <= {
  @hm.unsafe ```nix
    import ./use_remote_desktop.home.nix
  ```,
  find_home_server
}
