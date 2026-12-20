# 内蔵キーボード（ホストのファイルの keyd_ids）に、外付けとは別の配列（keyd_settings）を割り当てる。
{ host, ... }:
let
  # 外付け向けの既定設定と競合しないよう、内蔵キーボードの ID を既定設定から除外する。
  # IME の切り替えキーは内蔵でも外付けと揃える。
  alt = host.keyd_settings.alt // ime_toggle_key.alt_bindings;
  ime_toggle_key = import ../desktop/input/ime_toggle_key.nix { };
in
{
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
          ids = host.keyd_ids;
          settings = host.keyd_settings // {
            alt = alt;
          };
        };
      };
      exclude_default_ids = host.keyd_ids;
    }
  ];
}
