# 目的: 自分で操作する PC のデスクトップ（ログイン画面、Niri、オーバーレイとハブ、ロック、トレイ、音、背景、ディスプレイの配置、見た目）。
# 比較・ロールバック用の未使用要素は tests/hosts/test-niri-modular.toml でのみ選ぶ。
requires = ["greetd", "cosmic_files", "keyd", "niri_config", "niri_overlay", "swaylock", "swayidle", "nm_applet", "blueman_applet", "audio_controls", "swaybg", "display_layout", "desktop_appearance"]
needs = ["nixos_system"]

def config(gui):
    return {"nixos": {
        "environment.systemPackages": [pkg("gparted")],
        # Home Manager を使わないユーザー（mase）でも DejaVu へ落ちないよう、システム既定のフォントも同じ組にする。
        "fonts.packages": gui.font_packages,
        "fonts.fontconfig.defaultFonts": gui.default_fonts,
        "fonts.fontconfig.aliases": gui.font_aliases,
    }}
