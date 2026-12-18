cpu_boost <= { unsafe("cpu_boost.nix") }
emulate_aarch64 <= { unsafe("emulate_aarch64.nix") }
failure_notify <= { unsafe("failure_notify.nix") }
gpu_queue <= { unsafe("gpu_queue.nix") }
home_base <= {
  home.nixpkgs.config.allowUnfree = true
}
machine_base <= { unsafe("machine_base.nix"), github_git_protocol }
nix_ld <= {
  unsafe("nix_ld.nix"),
  nixos.programs.nix-ld.enable = true
}
oracle_cloud_agent <= {
  unsafe("oracle_cloud_agent.nix"),
  nixos.services.oracle-cloud-agent.enable = true
}
personal_folders <= { unsafe("personal_folders.nix") }
systemd_boot <= {
  nixos.boot.loader.systemd-boot.enable = true,
  nixos.boot.loader.efi.canTouchEfiVariables = true,
  nixos.boot.tmp.cleanOnBoot = true
}
wsl_default_user <= { unsafe("wsl_default_user.nix") }
