collect_xsaved <= { unsafe("collect_xsaved.home.nix"), failure_notify, gpu_queue, xsaved_base, find_home_server, assume("nixos_system"), assume("rocm_compute") }
serve_xsaved <= {
  unsafe("serve_xsaved.home.nix"), unsafe("serve_xsaved.nixos.nix"), unsafe("serve_xsaved.user.nix"),
  xsaved_base, tailnet_gate,
  nixos.services.postgresql.enable = true,
  pkgs.rsync in nixos.environment.systemPackages,
  nixos.services.openssh.settings.ClientAliveInterval = 30,
  nixos.services.openssh.settings.ClientAliveCountMax = 3,
  assume("nixos_system")
}
use_xsaved <= { unsafe("use_xsaved.user.nix"), tailnet_web, find_home_server, assume("nixos_system") }
xsaved_backup <= { unsafe("xsaved_backup.home.nix"), failure_notify, secrets, serve_xsaved }
xsaved_base <= { }
xsaved_data <= { unsafe("xsaved_data.user.nix"), xsaved_base, assume("has_data_disk") }
xsaved_web_resident <= { unsafe("xsaved_web_resident.home.nix"), failure_notify, serve_xsaved }
