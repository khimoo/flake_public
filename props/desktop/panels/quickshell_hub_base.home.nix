# 部品: Quickshell ハブ（統合スタートメニュー兼通知ハブ）の QML と、ハブが呼ぶ補助スクリプト。
# ハブをどう起動するかは quickshell_hub（全画面の layer-shell）か niri_overlay（Niri のオーバーレイ）が決める。
# Home Manager を使わないユーザー（mase）は /etc/xdg/quickshell/hub/ を読み、
# Home Manager を使うユーザーは checkout の live symlink（~/.config/quickshell/hub）を読む。
# terminal_exec は、Terminal=true のアプリを端末の中で開くために HubContent.qml が呼ぶ xdg-terminal-exec を用意する。
{
  config,
  lib,
  ...
}:
let
  _HUB_DIR = "props/desktop/panels/hub";
  dotfiles_mode = import ../../editor/dotfiles_mode.nix { };
in
{
  # 既定は Nix store、Dev モード ON 時だけ checkout を指す（docs/howtouse/dotfiles-mode.md）。
  xdg.configFile."quickshell/hub".source =
    config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/${dotfiles_mode.links_rel}/quickshell";
  # 画面共有（Zoom / Discord / OBS）中に通知ポップアップが映り込むのを防ぐ。
  local.niri_config.quickshell_hub_base = [
    {
      layer_rules = [
        ''
          layer-rule {
              match namespace="^quickshell-hub-notifications$"
              block-out-from "screencast"
          }''
      ];
    }
  ];
  local.dotfiles_mode.quickshell_hub_base = [
    {
      name = "quickshell";
      label = "Hub";
      store = "${../../.. + "/${_HUB_DIR}"}";
      checkout_rel = _HUB_DIR;
      reload = "quickshell";
      order = 20;
    }
  ];
}
