# 利用目的: CI が非公開 GCS バケットへ公開した署名済み NixOS クロージャを、ビルドなしで署名検証・取得・適用する（docs/howtouse/gce-cache-publish.md）。
{ config, pkgs, ... }:
let
  env = {
    FLAKE_DEPLOY_BUCKET = config.local.owner.flake_cache_bucket;
    FLAKE_DEPLOY_PUBLIC_KEY = config.local.owner.flake_cache_public_key;
    FLAKE_DEPLOY_READER_SA = config.local.owner.flake_cache_reader_sa;
    FLAKE_DEPLOY_SCRIPT = "${../../scripts/ci/flake-deploy.py}";
    FLAKE_DEPLOY_GCS_OBJECT = "${../../scripts/ci/gcs-object.py}";
  };
in
{
  home.packages = [
    (pkgs.writeShellApplication {
      name = "flake-deploy";
      runtimeInputs = [
        pkgs.python3
        pkgs.google-cloud-sdk
        pkgs.git
      ];
      runtimeEnv = env;
      text = (builtins.readFile ./flake-deploy.sh);
    })
  ];
}
