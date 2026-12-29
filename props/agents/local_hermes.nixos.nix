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
