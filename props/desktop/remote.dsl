serve_remote_desktop <= {
  expose_services,
  pkgs.waypipe in home.home.packages,
  pkgs.xwayland-satellite in home.home.packages,
  assume("linux")
}
use_remote_desktop <= { unsafe("use_remote_desktop.home.nix"), find_home_server, assume("linux") }
