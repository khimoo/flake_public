auto_upgrade <= { unsafe("auto_upgrade.nix") }
deploy_from_cache <= { unsafe("deploy_from_cache.nix") }
etc_nixos_link <= { unsafe("etc_nixos_link.nix"), private_repos }
remote_build <= { unsafe("remote_build.nix"), find_home_server, tailscale }
serve_builds <= { unsafe("serve_builds.nix") }
serve_kvm_builds <= { unsafe("serve_kvm_builds.nix"), serve_builds }
