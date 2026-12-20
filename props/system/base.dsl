automatic_gc <= {
  system.nix.gc.automatic = true,
  system.nix.gc.dates = ["weekly"],
  system.nix.gc.options = "--delete-older-than 30d"
}
backup_storage <= {
  system.unsafe ```nix
    import ./backup_storage.nixos.nix
  ```
}
cpu_boost <= {
  system.unsafe ```nix
    import ./cpu_boost.nixos.nix
  ```
}
emulate_aarch64 <= {
  system.unsafe ```nix
    import ./emulate_aarch64.nixos.nix
  ```
}
failure_notify <= {
  hm.unsafe ```nix
    import ./failure_notify.home.nix
  ```
}
gpu_queue <= {
  hm.unsafe ```nix
    import ./gpu_queue.home.nix
  ```
}
home_base <= {
  hm.nixpkgs.config.allowUnfree = true
}
nix_ld <= {
  system.programs.nix-ld.enable = true
}
oracle_cloud_agent <= {
  system.unsafe ```nix
    import ./oracle_cloud_agent.nixos.nix
  ```,
  system.services.oracle-cloud-agent.enable = true
}
personal_folders <= {
  system.unsafe ```nix
    import ./personal_folders.nixos.nix
  ```,
  system.unsafe ```nix
    import ../for-accounts.nix "personal_folders" ./personal_folders.user.nix
  ```
}
personal_pc <= {
  systemd_boot,
  network_manager,
  ssh_server,
  connect_ssh,
  tailscale,
  pipewire,
  desktop_system,
  ime_toggle_key,
  printing,
  bluetooth,
  call_audio,
  connect_ssh_tailnet
}
systemd_boot <= {
  system.boot.loader.systemd-boot.enable = true,
  system.boot.loader.efi.canTouchEfiVariables = true,
  system.boot.tmp.cleanOnBoot = true
}
wsl_default_user <= {
  system.unsafe ```nix
    import ../for-accounts.nix "wsl_default_user" ./wsl_default_user.user.nix
  ```
}
