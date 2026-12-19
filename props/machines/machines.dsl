machine_nixos_desktop <= {
  unsafe("machine_nixos_desktop.nixos.nix"),
  x86_64_linux,
  nixos_system,
  rocm_compute,
  cpu_boost,
  local_kvm,
  has_data_disk,
  personal_pc,
  personal_folders
}
machine_nixos_gce <= {
  unsafe("machine_nixos_gce.nixos.nix"),
  x86_64_linux,
  nixos_system,
  machine_base,
  ssh_server,
  connect_ssh,
  tailscale,
  connect_ssh_tailnet
}
machine_nixos_oci <= {
  unsafe("machine_nixos_oci.nixos.nix"),
  linux,
  nixos_system,
  machine_base,
  ssh_server,
  connect_ssh,
  tailscale,
  connect_ssh_tailnet
}
machine_nixos_spin713 <= {
  unsafe("machine_nixos_spin713.nixos.nix"),
  x86_64_linux,
  nixos_system,
  has_orientation_sensor,
  personal_pc,
  iio_niri,
  niri_no_animations,
  call_audio_virtual_sink,
  remote_build,
  nixos.zramSwap.enable = true,
  nixos.zramSwap.memoryPercent = 100,
  nixos.services.thermald.enable = true,
  pkgs.intel-media-driver in nixos.hardware.graphics.extraPackages,
  nixos.systemd.sleep.settings.Sleep.HibernateDelaySec = "10m",
  pkgs.sof-firmware in nixos.environment.systemPackages,
  pkgs.alsa-utils in nixos.environment.systemPackages
}
machine_nixos_work_wsl <= {
  unsafe("machine_nixos_work_wsl.nixos.nix"),
  x86_64_linux,
  nixos_system,
  runs_in_wsl,
  machine_base,
  gui,
  wsl_default_user,
  nixos.wsl.enable = true,
  nixos.wsl.startMenuLaunchers = true
}
personal_pc <= {
  machine_base,
  systemd_boot,
  network_manager,
  ssh_server,
  connect_ssh,
  tailscale,
  pipewire,
  gui,
  japanese_input,
  ime_toggle_key,
  desktop,
  printing,
  bluetooth,
  call_audio,
  twindesk,
  connect_ssh_tailnet
}
