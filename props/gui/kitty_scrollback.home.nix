# 手段: kitty のスクロールバックを Neovim（kitty-scrollback.nvim）で開き、
# 検索・選択・編集してシェルへ戻せるようにする（docs/architecture/kitty.md）。
{ pkgs, ... }:
{
  # kitty.conf の globinclude が読む。
  xdg.configFile."kitty/features/kitty_scrollback.conf".text = ''
    action_alias kitty_scrollback_nvim kitten ${pkgs.vimPlugins.kitty-scrollback-nvim}/python/kitty_scrollback_nvim.py
    # プラグインは遠隔操作で画面を読む。socket-only は、端末に届いた制御文字列からの操作を拒む。
    allow_remote_control socket-only
    listen_on unix:''${XDG_RUNTIME_DIR}/kitty
    # 直前のコマンドの出力を開くのに要る。enabled にすると、bash の vi モードが決めるカーソルの形を上書きする。
    shell_integration no-cursor
    map ctrl+shift+h kitty_scrollback_nvim
    map ctrl+shift+g kitty_scrollback_nvim --config ksb_builtin_last_cmd_output
    mouse_map ctrl+shift+right press ungrabbed combine : mouse_select_command_output : kitty_scrollback_nvim --config ksb_builtin_last_visited_cmd_output
  '';
}
