serve_remote_desktop <= {
  unsafe("serve_remote_desktop.nix"),
  expose_services,
  pkgs.waypipe in home.home.packages,
  pkgs.xwayland-satellite in home.home.packages
}
use_remote_desktop <= { unsafe("use_remote_desktop.nix"), find_home_server }
