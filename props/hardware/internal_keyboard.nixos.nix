# 内蔵キーボード（local.internalKeyboard.ids）に、外付けとは別の配列（local.internalKeyboard.settings）を割り当てる。
{ config, lib, ... }:
let
  cfg = config.local.internalKeyboard;
  # 外付け向けの既定設定と競合しないよう、内蔵キーボードの ID を既定設定から除外する。
  # IME の切り替えキーは内蔵でも外付けと揃える。
  alt = cfg.settings.alt // ime_toggle_key.alt_bindings;
  ime_toggle_key = import ../desktop/input/ime_toggle_key.nix { };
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
    local.keyd.internal_keyboard = [
      {
        extra_keyboards = {
          internal = {
            ids = cfg.ids;
            settings = cfg.settings // {
              alt = alt;
            };
          };
        };
        exclude_default_ids = cfg.ids;
      }
    ];
  };
}
