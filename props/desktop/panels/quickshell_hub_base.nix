# 部品: Quickshell ハブ（統合スタートメニュー兼通知ハブ）の QML と、ハブが呼ぶ補助スクリプト。
# ハブをどう起動するかは quickshell_hub（全画面の layer-shell）か niri_overlay（Niri のオーバーレイ）が決める。
# Home Manager を使わないユーザー（mase）は /etc/xdg/quickshell/hub/ を読み、
# Home Manager を使うユーザーは checkout の live symlink（~/.config/quickshell/hub）を読む。
# terminal_exec は、Terminal=true のアプリを端末の中で開くために HubContent.qml が呼ぶ xdg-terminal-exec を用意する。
{ pkgs }:
let
  _HUB_RUN_SH = ''
    dir="''${XDG_CONFIG_HOME:-$HOME/.config}/quickshell/hub"
    [[ -e "$dir/$1" ]] || dir=/etc/xdg/quickshell/hub
    exec qs -p "$dir/$1"
  '';
  hubRun = pkgs.writeShellApplication {
    name = "qs-hub-run";
    runtimeInputs = [ pkgs.quickshell ];
    text = _HUB_RUN_SH;
  };
in
# qs-hub-run <ファイル名>: ハブの QML のうち、指定したファイルを起点に Quickshell を起動する。
{
  run = hubRun;
}
