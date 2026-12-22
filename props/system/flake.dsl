auto_upgrade(m) <= {
  nixos.unsafe(m) ```nix
    import ./auto_upgrade.nixos.nix
  ```
}
deploy_from_cache(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./deploy_from_cache.home.nix
  ```
}
etc_nixos_link(m, u) <= {
  nixos.unsafe(m, u) ```nix
    import ./etc_nixos_link.user.nix
  ```,
  private_repos(m, u)
}
remote_build(m, u) <= {
  serve_builds(service_host(builds), service_user(builds)),
  ssh_route(m, u, service_host(builds), service_user(builds)),
  nixos.unsafe(m, m, service_host(builds), local_builds(m)) ```nix
    import ./remote_build.nixos.nix
  ```,
  nixos.unsafe(m, u, service_host(builds), architecture(service_host(builds)), build_features(service_host(builds))) ```nix
    import ./remote_build.user.nix
  ```,
  tailscale(m)
}
serve_builds(m, u) <= {
  expose_services(m, u),
  u in nixos.nix.settings.trusted-users(m)
}
