allow_unfree(m) <= {
  nixos.nixpkgs.config.allowUnfree(m) = true
}
automatic_gc(m) <= {
  nixos.nix.gc.automatic(m) = true,
  nixos.nix.gc.dates(m) = ["weekly"],
  nixos.nix.gc.options(m) = "--delete-older-than 30d"
}
automatic_store_optimisation(m) <= {
  nixos.nix.settings.auto-optimise-store(m) = true
}
backup_storage(m) <= {
  nixos.unsafe(m, backup_dir(m), data_device(m)) ```nix
    import ./backup_storage.nixos.nix
  ```
}
clean_tmp_on_boot(m) <= {
  nixos.boot.tmp.cleanOnBoot(m) = true
}
cpu_boost(m) <= {
  nixos.unsafe(m) ```nix
    import ./cpu_boost.nixos.nix
  ```
}
emulate_aarch64(m) <= {
  # aarch64-linux のプログラムを QEMU で動かし、aarch64 のホスト（nixos-oci）の構成をビルドできるようにする。
  # NixOS が Nix の extra-platforms にも aarch64-linux を足す。
  "aarch64-linux" in nixos.boot.binfmt.emulatedSystems(m)
}
failure_notify(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./failure_notify.home.nix
  ```
}
gpu_queue(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./gpu_queue.home.nix
  ```,
  home.local.gpuQueue.device(m, u) = gpu_device(m),
  nixos.unsafe(m) ```nix
    import ./gpu_queue.nixos.nix
  ```,
  nixos.local.gpuQueue.owner(m) = u
}
home_base(m, u) <= {
  home.nixpkgs.config.allowUnfree(m, u) = true
}
home_manager_cli(m) <= {
  nixos.unsafe(m) ```nix
    import ./home_manager_cli.nixos.nix
  ```
}
japanese_environment(m) <= {
  timezone(m, "Asia/Tokyo"),
  locale(m, "ja_JP.UTF-8")
}
locale(m, name) <= {
  nixos.i18n.defaultLocale(m) = name,
  nixos.i18n.extraLocaleSettings.LC_ADDRESS(m) = name,
  nixos.i18n.extraLocaleSettings.LC_IDENTIFICATION(m) = name,
  nixos.i18n.extraLocaleSettings.LC_MEASUREMENT(m) = name,
  nixos.i18n.extraLocaleSettings.LC_MONETARY(m) = name,
  nixos.i18n.extraLocaleSettings.LC_NAME(m) = name,
  nixos.i18n.extraLocaleSettings.LC_NUMERIC(m) = name,
  nixos.i18n.extraLocaleSettings.LC_PAPER(m) = name,
  nixos.i18n.extraLocaleSettings.LC_TELEPHONE(m) = name,
  nixos.i18n.extraLocaleSettings.LC_TIME(m) = name
}
low_priority_nix(m) <= {
  nixos.nix.daemonCPUSchedPolicy(m) = "idle",
  nixos.nix.daemonIOSchedClass(m) = "idle"
}
maintain_nix_store(m) <= { automatic_gc(m), automatic_store_optimisation(m) }
network_manager_access(m, u) <= { "networkmanager" in account.extraGroups(m, u) }
nix_ld(m) <= {
  nixos.programs.nix-ld.enable(m) = true
}
oracle_cloud_agent(m) <= {
  nixos.unsafe(m) ```nix
    import ./oracle_cloud_agent.nixos.nix
  ```,
  nixos.services.oracle-cloud-agent.enable(m) = true
}
passwordless_rebuild(m, u) <= {
  nixos.unsafe(m, u) ```nix
    import ./passwordless_rebuild.user.nix
  ```,
  system_administration(m, u)
}
personal_folders(m, u) <= {
  # btrfs の subvol= は subvol の根しか指せないので、subvol をホームへ直接マウントする形では、ユーザーを足すたびに
  # subvol を手で作ることになる。1 つの subvol をここに載せ、各ホームへは personal_folders.user.nix が bind mount する。
  nixos.fileSystems."/mnt/personal".device(m) = data_device(m),
  nixos.fileSystems."/mnt/personal".fsType(m) = "btrfs",
  nixos.fileSystems."/mnt/personal".options(m) = ["subvol=@personal", "noatime", "compress=zstd"],
  nixos.unsafe(m, u) ```nix
    import ./personal_folders.user.nix
  ```
}
personal_pc(m) <= {
  network_manager(m),
  ssh_server(m),
  tailscale(m),
  pipewire(m),
  desktop_system(m),
  ime_toggle_key(m),
  printing(m),
  bluetooth(m),
  removable_media(m),
  call_audio(m)
}
sudo_ssh_agent(m) <= {
  nixos.unsafe(m) ```nix
    import ./sudo_ssh_agent.nixos.nix
  ```
}
system_administration(m, u) <= { "wheel" in account.extraGroups(m, u) }
timezone(m, name) <= {
  nixos.time.timeZone(m) = name
}
wsl_default_user(m, u) <= {
  nixos.wsl.defaultUser(m) = u
}
