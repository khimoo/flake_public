# 道具: 音量と画面の明るさの操作（pwvucontrol、wpctl、brightnessctl とそのキー割り当て）。
{ pkgs }:
let
  _BRIGHTNESS_STEP_SH = "\ncase \"\${1:-}\" in\n    up|down) ;;\n    *) exit 2 ;;\nesac\n\n# キーを連打しても、直前の書き込みが終わってから実輝度を読む。\nexec 9>\"\${XDG_RUNTIME_DIR:?}/niri-brightness-step.lock\"\nflock 9\n\ninfo=$(brightnessctl --class=backlight --machine-readable info)\nIFS=, read -r device _ current _ maximum <<< \"$info\"\ntarget=$current\n\n# 表示用に丸めた % ではなく、機器の実輝度で次の段を探す。\nfor percent in 0 1 {5..100..5}; do\n    level=$(( (maximum * percent + 50) / 100 ))\n    if [[ $1 == up ]]; then\n        if (( level > current )); then\n            target=$level\n            break\n        fi\n    else\n        if (( level >= current )); then\n            break\n        fi\n        target=$level\n    fi\ndone\n\nif (( target != current )); then\n    brightnessctl --class=backlight --device=\"$device\" --quiet set \"$target\"\nfi\n";
in
{
  needs = [ "nixos_system" ];
  nixos =
    { }:
    let
      step = pkgs.writeShellApplication {
        name = "niri-brightness-step";
        runtimeInputs = [
          pkgs.brightnessctl
          pkgs.util-linux
        ];
        text = _BRIGHTNESS_STEP_SH;
      };
    in
    {
      environment.systemPackages = [
        pkgs.pwvucontrol
        pkgs.wireplumber
        pkgs.brightnessctl
        step
      ];
      services.udev.packages = [ (pkgs.callPackage ../../packages/hhkb-bt-audio { }) ];
    };
  writes =
    { niri_config }:
    [
      {
        target = "niri_config";
        kwargs = {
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
        };
      }
    ];
}
