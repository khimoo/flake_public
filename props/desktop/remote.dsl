serve_remote_desktop(m, u) <= {
  expose_services(m, u),
  pkgs.waypipe in home.home.packages(m, u),
  pkgs.xwayland-satellite in home.home.packages(m, u)
}
use_remote_desktop(m, u) <= {
  serve_remote_desktop(service_host(remote_desktop), service_user(remote_desktop)),
  ssh_route(m, u, service_host(remote_desktop), service_user(remote_desktop)),
  home.unsafe(m, u, service_host(remote_desktop)) ```nix
    import ./use_remote_desktop.home.nix
  ```
}
