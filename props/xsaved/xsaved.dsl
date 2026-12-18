collect_xsaved <= { unsafe("collect_xsaved.nix"), failure_notify, gpu_queue, xsaved_base, find_home_server }
serve_xsaved <= {
  unsafe("serve_xsaved.nix"),
  xsaved_base, tailnet_gate,
  nixos.services.postgresql.enable = true,
  pkgs.rsync in nixos.environment.systemPackages,
  nixos.services.openssh.settings.ClientAliveInterval = 30,
  nixos.services.openssh.settings.ClientAliveCountMax = 3
}
use_xsaved <= { unsafe("use_xsaved.nix"), tailnet_web, find_home_server }
xsaved_backup <= { unsafe("xsaved_backup.nix"), failure_notify, secrets, serve_xsaved }
xsaved_base <= { unsafe("xsaved_base.nix") }
xsaved_data <= { unsafe("xsaved_data.nix"), xsaved_base }
xsaved_web_resident <= { unsafe("xsaved_web_resident.nix"), failure_notify, serve_xsaved }
