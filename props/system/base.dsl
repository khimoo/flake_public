allow_unfree <= {
  system.nixpkgs.config.allowUnfree = true
}
automatic_gc <= {
  system.nix.gc.automatic = true,
  system.nix.gc.dates = ["weekly"],
  system.nix.gc.options = "--delete-older-than 30d"
}
automatic_store_optimisation <= {
  system.nix.settings.auto-optimise-store = true
}
backup_storage <= {
  system.unsafe ```nix
    import ./backup_storage.nixos.nix
  ```
}
clean_tmp_on_boot <= {
  system.boot.tmp.cleanOnBoot = true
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
home_manager_cli <= {
  system.unsafe ```nix
    import ./home_manager_cli.nixos.nix
  ```
}
japanese_environment <= {
  timezone("Asia/Tokyo"),
  locale("ja_JP.UTF-8")
}
locale(name) <= {
  system.i18n.defaultLocale = name,
  system.i18n.extraLocaleSettings.LC_ADDRESS = name,
  system.i18n.extraLocaleSettings.LC_IDENTIFICATION = name,
  system.i18n.extraLocaleSettings.LC_MEASUREMENT = name,
  system.i18n.extraLocaleSettings.LC_MONETARY = name,
  system.i18n.extraLocaleSettings.LC_NAME = name,
  system.i18n.extraLocaleSettings.LC_NUMERIC = name,
  system.i18n.extraLocaleSettings.LC_PAPER = name,
  system.i18n.extraLocaleSettings.LC_TELEPHONE = name,
  system.i18n.extraLocaleSettings.LC_TIME = name
}
low_priority_nix <= {
  system.nix.daemonCPUSchedPolicy = "idle",
  system.nix.daemonIOSchedClass = "idle"
}
maintain_nix_store <= { automatic_gc, automatic_store_optimisation }
network_manager_access <= { "networkmanager" in account.extraGroups }
nix_ld <= {
  system.programs.nix-ld.enable = true
}
oracle_cloud_agent <= {
  system.unsafe ```nix
    import ./oracle_cloud_agent.nixos.nix
  ```,
  system.services.oracle-cloud-agent.enable = true
}
passwordless_rebuild <= {
  system.unsafe ```nix
    import ../for-accounts.nix "passwordless_rebuild" ./passwordless_rebuild.user.nix
  ```,
  system_administration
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
sudo_ssh_agent <= {
  system.unsafe ```nix
    import ./sudo_ssh_agent.nixos.nix
  ```
}
system_administration <= { "wheel" in account.extraGroups }
timezone(name) <= {
  system.time.timeZone = name
}
wsl_default_user <= {
  system.unsafe ```nix
    import ../for-accounts.nix "wsl_default_user" ./wsl_default_user.user.nix
  ```
}
