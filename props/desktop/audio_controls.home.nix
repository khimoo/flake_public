# 道具: 音量と画面の明るさの操作（pwvucontrol、wpctl、brightnessctl とそのキー割り当て）。
{ ... }:
{
  local.niri_config.audio_controls = [
    {
      binds = [
        "XF86AudioRaiseVolume allow-when-locked=true { spawn-sh \"wpctl set-volume @DEFAULT_AUDIO_SINK@ 0.05+ -l 1.0\"; }"
        "XF86AudioLowerVolume allow-when-locked=true { spawn-sh \"wpctl set-volume @DEFAULT_AUDIO_SINK@ 0.05-\"; }"
        "XF86AudioMute allow-when-locked=true { spawn-sh \"wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle\"; }"
        "XF86AudioMicMute allow-when-locked=true { spawn-sh \"wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle\"; }"
        "XF86MonBrightnessUp allow-when-locked=true { spawn \"niri-brightness-step\" \"up\"; }"
        "XF86MonBrightnessDown allow-when-locked=true { spawn \"niri-brightness-step\" \"down\"; }"
      ];
      window_rules = [
        ''
          window-rule {
              match app-id="pwvucontrol$"
              open-floating true
          }''
      ];
    }
  ];
}
