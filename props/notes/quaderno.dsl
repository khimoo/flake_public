quaderno(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./quaderno.home.nix
  ```,
  failure_notify(m, u)
}
quaderno_exchange(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./quaderno_exchange.home.nix
  ```,
  quaderno(m, u)
}
serve_quaderno_archive(m, u) <= {
  expose_services(m, u),
  home.unsafe(m, u, backup_dir(m), quaderno_archive(m)) ```nix
    import ./serve_quaderno_archive.home.nix
  ```,
  nixos.unsafe(m, u, backup_dir(m), quaderno_archive(m)) ```nix
    import ./serve_quaderno_archive.user.nix
  ```,
  backup_storage(m)
}
use_quaderno_archive(m, u) <= {
  serve_quaderno_archive(service_host(quaderno_archive), service_user(quaderno_archive)),
  ssh_route(m, u, service_host(quaderno_archive), service_user(quaderno_archive)),
  home.unsafe(m, u, service_host(quaderno_archive)) ```nix
    import ./use_quaderno_archive.home.nix
  ```,
  quaderno(m, u)
}
