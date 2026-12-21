{
  modules = [ ./hardware.nix ];
  hostname = "nixos-oci";
  system = "aarch64-linux";
  kind = "nixos";
  state_version = "26.11";
  users = {
    pomu = {
      # xsaved の値は hosts/purposes.dsl の事実（xsaved_database 等）。バックアップ（xsaved_backup）の秘密は
      # secrets/xsaved-backup.yaml（nixos-oci 専用の age 鍵でも復号できる。docs/howtouse/xsaved.md）。
    };
  };
}
