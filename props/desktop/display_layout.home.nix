# 道具: ディスプレイの配置（kanshi、wdisplays、プロファイル切替ランチャー kanshi-switch）。
# Home Manager ユーザーは ~/.config/kanshi を checkout への live symlink にし、wdisplays の
# "Save to kanshi Config" で保存したプロファイルを即座に反映しつつ Git で宣言的に管理する。
# Home Manager を使わないユーザー（mase）や checkout 未配置時は /etc/kanshi/config へフォールバックする。
# kanshi は正本を選択中のプロファイルが先頭になるよう並べ替えた $XDG_RUNTIME_DIR/kanshi/config を読む。
# 設計根拠（wdisplays 1.3.0・kanshi 1.9.0 の挙動）は docs/architecture/niri.md を参照。
# wdisplays 1.3.0 の "Save to kanshi Config" を既定で有効にする。
{
  config,
  lib,
  ...
}:
let
  _KANSHI_DIR = "props/desktop/kanshi";
  dotfiles_mode = import ../editor/dotfiles_mode.nix { };
in
{
  # ディレクトリ単位の symlink。既定は Nix store、Dev モード ON 時だけ checkout を指す（wdisplays は一時ファイル→rename で保存する）。
  xdg.configFile.kanshi.source = config.lib.file.mkOutOfStoreSymlink (
    ((config.home.homeDirectory + "/") + dotfiles_mode.links_rel) + "/kanshi"
  );
  dconf.settings = {
    "network/cycles/wdisplays" = {
      save-kanshi-config = true;
    };
  };
  local.dotfiles_mode.display_layout = [
    {
      name = "kanshi";
      label = "kanshi";
      store = "${../.. + "/${_KANSHI_DIR}"}";
      checkout_rel = _KANSHI_DIR;
      reload = "kanshi";
      order = 30;
    }
  ];
}
