# 内蔵キーボード（local.internalKeyboard.ids）に、外付けとは別の配列（local.internalKeyboard.settings）を割り当てる。
{ config, lib, ... }:
let
  cfg = config.local.internalKeyboard;
in
{
  options.local.internalKeyboard = {
    ids = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "内蔵キーボードのデバイス ID。";
    };
    settings = lib.mkOption {
      type = lib.types.attrsOf (lib.types.attrsOf lib.types.str);
      default = { };
      description = "内蔵キーボードの keyd 配列。各キーが層の名前で、その値がキーからバインドへの対応。";
    };
  };
  config = {
    environment.etc."libinput/local-overrides.quirks".text = ''
      [Serial Keyboards]
      MatchUdevType=keyboard
      MatchName=keyd virtual keyboard
      AttrKeyboardIntegration=internal
    '';
    services.keyd.keyboards = {
      internal = {
        inherit (cfg) ids settings;
      };
      # 外付け向けの既定設定と競合しないよう、内蔵キーボードの ID を既定設定から除外する。
      default.ids = map (id: "-${id}") cfg.ids;
    };
  };
}
