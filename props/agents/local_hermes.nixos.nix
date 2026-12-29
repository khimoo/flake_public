# 目的: このホストの中だけで使う Hermes の設定の骨格を固定する。Webapp は動かさず、外からの接続も、秘密も持たない。
# serve_hermes も同じファイルを書くので、同じホストで両方を選ぶと評価が止まる。
{
  config,
  lib,
  pkgs,
  ...
}:
let
  hermes = import ./hermes.nix { inherit lib; };
  inherit (config.local.hermes) providers;
in
{
  # config.yaml の providers。hermes.nix の provider_entry で作れる。
  options.local.hermes.providers = lib.mkOption {
    type = lib.types.attrsOf lib.types.anything;
    default = { };
  };
  config.environment.etc."hermes/config.yaml".source =
    (pkgs.formats.yaml { }).generate "hermes-managed.yaml"
      (
        lib.recursiveUpdate hermes.base_settings hermes.resident_settings
        // {
          webapp.enabled = false;
        }
        // lib.optionalAttrs (providers != { }) { inherit providers; }
      );
}
