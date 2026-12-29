{ lib, ... }:
let
  inherit (lib) mkOption types;
  model = types.submodule {
    options = {
      name = mkOption { type = types.str; };
      contextWindow = mkOption { type = types.ints.positive; };
      maxOutputTokens = mkOption {
        type = types.ints.positive;
        default = 16384;
      };
    };
  };
in
{
  options.local.llm = {
    providers = mkOption {
      type = types.attrsOf (
        types.submodule {
          options = {
            name = mkOption { type = types.str; };
            baseUrl = mkOption { type = types.str; };
            models = mkOption { type = types.attrsOf model; };
          };
        }
      );
      default = { };
    };
    titleModel = mkOption {
      type = types.nullOr types.str;
      default = null;
    };
  };
  options.local.t3code.shareRolesWithRepo = mkOption {
    type = types.bool;
    default = true;
  };
}
