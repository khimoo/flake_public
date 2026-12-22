collect_xsaved(m, u) <= {
  serve_xsaved(service_host(xsaved), service_user(xsaved)),
  ssh_route(m, u, service_host(xsaved), service_user(xsaved)),
  home.unsafe(m, u, service_host(xsaved), service_user(xsaved), xsaved_database(service_host(xsaved), service_user(xsaved)), xsaved_cookies_from_browser(m, u), xsaved_hsa_override(m, u), xsaved_ml_extra(m, u), xsaved_check_mount(m, u)) ```nix
    import ./collect_xsaved.home.nix
  ```,
  failure_notify(m, u),
  gpu_queue(m, u)
}
serve_xsaved(m, u) <= {
  expose_services(m, u),
  tailnet_gate(m),
  nixos.local.xsaved.owner(m) = u,
  home.unsafe(m, u, xsaved_database(m, u), xsaved_web_port(m, u), xsaved_ml_extra(m, u)) ```nix
    import ./serve_xsaved.home.nix
  ```,
  nixos.unsafe(m) ```nix
    import ./serve_xsaved.nixos.nix
  ```,
  nixos.unsafe(m, u, xsaved_database(m, u), xsaved_web_port(m, u), xsaved_ml_extra(m, u)) ```nix
    import ./serve_xsaved.user.nix
  ```,
  nixos.services.postgresql.enable(m) = true,
  pkgs.rsync in nixos.environment.systemPackages(m),
  nixos.services.openssh.settings.ClientAliveInterval(m) = 30,
  nixos.services.openssh.settings.ClientAliveCountMax(m) = 3
}
use_xsaved(m, u) <= {
  serve_xsaved(service_host(xsaved), service_user(xsaved)),
  ssh_route(m, u, service_host(xsaved), service_user(xsaved)),
  nixos.local.tailnet_gate.allow.xsaved(service_host(xsaved)) has m,
  nixos.unsafe(m, service_host(xsaved)) ```nix
    import ./use_xsaved.nixos.nix
  ```
}
xsaved_backup(m, u) <= {
  home.unsafe(m, u, xsaved_database(m, u), xsaved_web_port(m, u), xsaved_ml_extra(m, u), xsaved_backup_repository(m, u)) ```nix
    import ./xsaved_backup.home.nix
  ```,
  failure_notify(m, u),
  secrets(m, u),
  serve_xsaved(m, u)
}
xsaved_data(m, u) <= {
  nixos.unsafe(m, u, xsaved_data_subvolume(m, u), xsaved_check_mount(m, u), data_device(m)) ```nix
    import ./xsaved_data.user.nix
  ```
}
xsaved_web_resident(m, u) <= {
  home.unsafe(m, u, xsaved_database(m, u), xsaved_web_port(m, u), xsaved_ml_extra(m, u)) ```nix
    import ./xsaved_web_resident.home.nix
  ```,
  failure_notify(m, u),
  serve_xsaved(m, u)
}
