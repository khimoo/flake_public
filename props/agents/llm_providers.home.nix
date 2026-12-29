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
      description = "Pi と OpenCode に足す、OpenAI 互換のモデルサーバー";
    };
    titleModel = mkOption {
      type = types.nullOr types.str;
      default = null;
      description = "OpenCode が会話の題名を付けるときのモデル。null なら OpenCode の既定に任せる";
    };
  };
  options.local.t3code.shareRolesWithRepo = mkOption {
    type = types.bool;
    default = true;
    description = "pstack の役割の表（roles.json）を、設定 repo と共有する";
  };
}
