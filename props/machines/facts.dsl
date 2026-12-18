has_data_disk <= { unsafe("has_data_disk.nix") }
has_orientation_sensor <= { unsafe("has_orientation_sensor.nix") }
linux <= { unsafe("linux.nix") }
local_kvm <= { unsafe("local_kvm.nix") }
nixos_system <= { unsafe("nixos_system.nix") }
rocm_compute <= { unsafe("rocm_compute.nix") }
runs_in_wsl <= { unsafe("runs_in_wsl.nix") }
x86_64_linux <= { unsafe("x86_64_linux.nix"), linux }
