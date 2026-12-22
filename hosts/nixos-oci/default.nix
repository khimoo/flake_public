# nixos-oci: このマシンの値とアカウント。利用目的の選択は hosts/purposes.dsl。
{
  lib,
  ...
}:
{
  imports = [ ./hardware.nix ];

  networking.hostName = "nixos-oci";
  system.stateVersion = "26.11";

  users.users.pomu = {
    isNormalUser = true;
    description = "pomu";
    # xsaved の値は hosts/purposes.dsl の事実（xsaved_database 等）。バックアップ（xsaved_backup）の秘密は
    # secrets/xsaved-backup.yaml（nixos-oci 専用の age 鍵でも復号できる。docs/howtouse/xsaved.md）。
  };

  home-manager.users.pomu.home.stateVersion = lib.mkDefault "26.11";
}