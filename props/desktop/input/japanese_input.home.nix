# 目的: 日本語の入力（fcitx5 と Meltype）。
# Meltype はローマ字を打つだけで英語と日本語を見分ける。端末の Neovim は skkeleton（nvim_skkeleton.home.nix）で打つ。
{ config, pkgs, ... }:
{
  i18n.inputMethod.fcitx5.addons = [
    pkgs.fcitx5-gtk
    (pkgs.callPackage ./meltype { })
  ];
  # 入力メソッドの一覧（~/.config/fcitx5/profile）。Home Manager は ~/.config/fcitx5 を丸ごと Nix のリンクにするので、
  # fcitx5 と設定画面はここに何も保存できない（ここに書いていない設定は fcitx5 の既定のまま）。変えるときはこのファイルを直す。
  # 1 つ目の keyboard-us は IME を切ったとき（Ctrl+Space）の配列、Meltype を既定にする。
  i18n.inputMethod.fcitx5.settings.inputMethod = {
    GroupOrder = {
      "0" = "Default";
    };
    "Groups/0" = {
      Name = "Default";
      "Default Layout" = "us";
      DefaultIM = "meltype";
    };
    "Groups/0/Items/0" = {
      Name = "keyboard-us";
      Layout = "";
    };
    "Groups/0/Items/1" = {
      Name = "meltype";
      Layout = "";
    };
  };
  # Wine など XIM のアプリで、未確定の文字をアプリの中に出す。Wine はこの方式ではキャレットの位置を fcitx5 に伝えないので、
  # 候補のウィンドウはアプリの左上に出る。fcitx5 が真と読むのは "True" だけで、Nix の true（"true" になる）は使えない。
  i18n.inputMethod.fcitx5.settings.addons.xim.globalSection.UseOnTheSpot = "True";
}
