# 道具: 音量と画面の明るさの操作（pwvucontrol、wpctl、brightnessctl とそのキー割り当て）。
{ pkgs, ... }:
let
  _BRIGHTNESS_STEP_SH = "\ncase \"\${1:-}\" in\n    up|down) ;;\n    *) exit 2 ;;\nesac\n\n# キーを連打しても、直前の書き込みが終わってから実輝度を読む。\nexec 9>\"\${XDG_RUNTIME_DIR:?}/niri-brightness-step.lock\"\nflock 9\n\ninfo=$(brightnessctl --class=backlight --machine-readable info)\nIFS=, read -r device _ current _ maximum <<< \"$info\"\ntarget=$current\n\n# 表示用に丸めた % ではなく、機器の実輝度で次の段を探す。\nfor percent in 0 1 {5..100..5}; do\n    level=$(( (maximum * percent + 50) / 100 ))\n    if [[ $1 == up ]]; then\n        if (( level > current )); then\n            target=$level\n            break\n        fi\n    else\n        if (( level >= current )); then\n            break\n        fi\n        target=$level\n    fi\ndone\n\nif (( target != current )); then\n    brightnessctl --class=backlight --device=\"$device\" --quiet set \"$target\"\nfi\n";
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
  services.udev.packages = [ (pkgs.callPackage ./hhkb-bt-audio { }) ];
}
