auto_upgrade <= { unsafe("auto_upgrade.nixos.nix"), assume("nixos_system") }
deploy_from_cache <= { unsafe("deploy_from_cache.home.nix"), assume("linux") }
etc_nixos_link <= { unsafe("etc_nixos_link.user.nix"), private_repos }
remote_build <= { unsafe("remote_build.nixos.nix"), unsafe("remote_build.user.nix"), find_home_server, tailscale }
serve_builds <= { unsafe("serve_builds.user.nix") }
serve_kvm_builds <= { serve_builds, assume("local_kvm") }
