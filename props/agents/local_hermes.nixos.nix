{
  config,
  lib,
  pkgs,
  ...
}:
let
  hermes = import ./hermes.nix { inherit lib; };
  inherit (config.local.hermes) providers defaultProvider;
in
{
  imports = [ ./hermes_mode.nixos.nix ];
  options.local.hermes.providers = lib.mkOption {
    type = lib.types.attrsOf (lib.types.attrsOf lib.types.anything);
    default = { };
    description = "Hermes の config.yaml の providers。hermes.nix の provider_entry で作る";
  };
  options.local.hermes.defaultProvider = lib.mkOption {
    type = lib.types.nullOr lib.types.str;
    default = null;
    description = "既定のモデルを出す providers の名前。選ぶと、hermes model では既定のモデルを変えられなくなる";
  };
  config.environment.etc."hermes/config.yaml".source =
    (pkgs.formats.yaml { }).generate "hermes-managed.yaml"
      (
        lib.recursiveUpdate hermes.base_settings hermes.resident_settings
        // {
          webapp.enabled = false;
        }
        // lib.optionalAttrs (providers != { }) { inherit providers; }
        // lib.optionalAttrs (defaultProvider != null) {
          model = {
            provider = defaultProvider;
            default = providers.${defaultProvider}.default_model;
          };
        }
      );
}
