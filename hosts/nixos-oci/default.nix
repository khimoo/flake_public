{
  from = [ ../../props ];
  modules = [ ./hardware.nix ];
  hostname = "nixos-oci";
  system = "aarch64-linux";
  kind = "nixos";
  state_version = "26.11";
  timezone = "Asia/Tokyo";
  purposes = [
    "automatic_gc"
    "connect_ssh_tailnet"
    "oracle_cloud_agent"
    "auto_upgrade"
  ];
  users = {
    pomu = {
      purposes = [
        "github_git_protocol"
        "expose_services"
        "serve_xsaved"
        "xsaved_web_resident"
        "xsaved_backup"
        "etc_nixos_link"
      ];
      admin = true;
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
