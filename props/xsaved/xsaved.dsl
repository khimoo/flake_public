collect_xsaved <= {
  hm.unsafe ```nix
    import ./collect_xsaved.home.nix
  ```,
  failure_notify, gpu_queue, find_home_server
}
serve_xsaved <= {
  hm.unsafe ```nix
    import ./serve_xsaved.home.nix
  ```,
  system.unsafe ```nix
    import ./serve_xsaved.nixos.nix
  ```,
  system.unsafe ```nix
    import ../for-accounts.nix "serve_xsaved" ./serve_xsaved.user.nix
  ```,
  tailnet_gate,
  system.services.postgresql.enable = true,
  pkgs.rsync in system.environment.systemPackages,
  system.services.openssh.settings.ClientAliveInterval = 30,
  system.services.openssh.settings.ClientAliveCountMax = 3
}
use_xsaved <= {
  system.unsafe ```nix
    import ./use_xsaved.user.nix
  ```,
  find_home_server
}
xsaved_backup <= {
  hm.unsafe ```nix
    import ./xsaved_backup.home.nix
  ```,
  failure_notify, secrets, serve_xsaved
}
xsaved_data <= {
  system.unsafe ```nix
    import ../for-accounts.nix "xsaved_data" ./xsaved_data.user.nix
  ```
}
xsaved_web_resident <= {
  hm.unsafe ```nix
    import ./xsaved_web_resident.home.nix
  ```,
  failure_notify, serve_xsaved
}
