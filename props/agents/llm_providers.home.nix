# 手段: このホームのエージェントが使う、OpenAI 互換のモデルの宣言。t3code_standalone が OpenCode と Pi の設定にする。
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
    # キーは、エージェントでモデルを選ぶときに使う提供元の ID。models のキーは、サーバーに送るモデルの ID。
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
    # OpenCode が会話の題名を付けるモデル（<提供元の ID>/<モデルの ID>#<推論量>）。
    titleModel = mkOption {
      type = types.nullOr types.str;
      default = null;
    };
  };
  # 役割ごとのモデルの表（roles.json）を、設定 repo に置いて全ホストで共有する。使えるモデルが違うホストでは false にする。
  options.local.t3code.shareRolesWithRepo = mkOption {
    type = types.bool;
    default = true;
  };
}
