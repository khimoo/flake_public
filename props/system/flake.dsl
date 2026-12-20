auto_upgrade <= {
  system.unsafe ```nix
    import ./auto_upgrade.nixos.nix
  ```
}
deploy_from_cache <= {
  hm.unsafe ```nix
    import ./deploy_from_cache.home.nix
  ```
}
etc_nixos_link <= {
  system.unsafe ```nix
    import ../for-accounts.nix "etc_nixos_link" ./etc_nixos_link.user.nix
  ```,
  private_repos
}
remote_build <= {
  system.unsafe ```nix
    import ./remote_build.nixos.nix
  ```,
  system.unsafe ```nix
    import ../for-accounts.nix "remote_build" ./remote_build.user.nix
  ```,
  find_home_server, tailscale
}
serve_builds <= {
  system.unsafe ```nix
    import ../for-accounts.nix "serve_builds" ./serve_builds.user.nix
  ```
}
serve_kvm_builds <= { serve_builds }
