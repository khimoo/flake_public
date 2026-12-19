cpu_boost <= { unsafe("cpu_boost.nixos.nix"), assume("nixos_system") }
emulate_aarch64 <= { unsafe("emulate_aarch64.nixos.nix"), assume("x86_64_linux"), assume("nixos_system") }
failure_notify <= { unsafe("failure_notify.home.nix") }
gpu_queue <= { unsafe("gpu_queue.home.nix"), assume("nixos_system"), assume("rocm_compute") }
home_base <= {
  home.nixpkgs.config.allowUnfree = true
}
machine_base <= { unsafe("machine_base.nixos.nix"), github_git_protocol }
nix_ld <= {
  nixos.programs.nix-ld.enable = true,
  assume("nixos_system")
}
oracle_cloud_agent <= {
  unsafe("oracle_cloud_agent.nixos.nix"),
  nixos.services.oracle-cloud-agent.enable = true,
  assume("nixos_system")
}
personal_folders <= { unsafe("personal_folders.nixos.nix"), unsafe("personal_folders.user.nix"), assume("has_data_disk") }
systemd_boot <= {
  nixos.boot.loader.systemd-boot.enable = true,
  nixos.boot.loader.efi.canTouchEfiVariables = true,
  nixos.boot.tmp.cleanOnBoot = true
}
wsl_default_user <= { unsafe("wsl_default_user.nixos.nix") }
