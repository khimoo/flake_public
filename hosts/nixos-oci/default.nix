{
  from = [ ../../props ];
  modules = [ ./hardware.nix ];
  hostname = "nixos-oci";
  system = "aarch64-linux";
  kind = "nixos";
  state_version = "26.11";
  purposes = [
    "japanese_environment"
    "maintain_nix_store"
    "low_priority_nix"
    "sudo_ssh_agent"
    "home_manager_cli"
    "allow_unfree"
    "passwordless_administration"
    "connect_ssh_tailnet"
    "oracle_cloud_agent"
    "auto_upgrade"
    "tcp_bbr"
  ];
  users = {
    pomu = {
      purposes = [
        # 権限
        "system_administration"
        "passwordless_rebuild"
        "network_manager_access"
        # このマシンが引き受けること
        "github_git_protocol"
        "expose_services"
        "serve_xsaved"
        "serve_outbound_proxy"
        "xsaved_web_resident"
        "xsaved_backup"
        "etc_nixos_link"
      ];
      # pomu が動かす xsaved の DB と検索の値。取得と計算は nixos-desktop の collect_xsaved が行う。
      # バックアップ（xsaved_backup）の秘密は secrets/xsaved-backup.yaml（nixos-oci 専用の age 鍵でも復号できる。docs/howtouse/xsaved.md）。
      xsaved = {
        database = "xsaved";
        web_port = 8765;
        ml_extra = "ml-cpu";
        backup_repository = "rclone:gdrive-xsaved:xsaved-oci-backup";
      };
    };
  };
}
