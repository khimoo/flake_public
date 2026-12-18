# smart-splits.nvim の kitty backend が kitty @ kitten で呼ぶスクリプト。プラグイン同梱の
# install-kittens.bash は ~/.config/kitty/ へ命令的にコピーする作りだが、nixpkgs の vimPlugins が
# 同じファイルを持っているので宣言的に置ける。Neovim 側（nvim_smart_splits.nix）と同じパッケージ。
{ config, pkgs }:
let
  _CONFIG_FILE = "modules/home-manager/gui/kitty/kitty.conf";
in
{
  writes =
    { dotfiles_mode }:
    [
      {
        target = "dotfiles_mode";
        kwargs = {
          name = "kitty";
          label = "kitty";
          store = "${../.. + "/${_CONFIG_FILE}"}";
          checkout_rel = _CONFIG_FILE;
          reload = "kitty";
          order = 40;
        };
      }
    ];
  home =
    {
      user,
      dotfiles_mode,
      fonts,
    }:
    let
      kitten =
        { name }:
        "${pkgs.vimPlugins.smart-splits-nvim}${"/kitty/" + name}";
    in
    {
      # ファイル単位の symlink なので、同じ ~/.config/kitty/ に font.conf と kitten を置ける。
      # 既定は Nix store、Dev モード ON 時だけ checkout を指す（docs/howtouse/dotfiles-mode.md）。
      xdg.configFile."kitty/kitty.conf".source = config.lib.file.mkOutOfStoreSymlink (
        ((user.home + "/") + dotfiles_mode.links_rel) + "/kitty"
      );
      # kitty.conf の include が読む。
      xdg.configFile."kitty/font.conf".text = "font_family ${fonts.terminal_font.name}\n";
      # kitty.conf の neighboring_window / relative_resize が読む。
      xdg.configFile."kitty/neighboring_window.py".source = kitten { name = "neighboring_window.py"; };
      xdg.configFile."kitty/relative_resize.py".source = kitten { name = "relative_resize.py"; };
      xdg.configFile."kitty/split_window.py".source = kitten { name = "split_window.py"; };
    };
}
