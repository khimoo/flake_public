{
  config,
  lib,
  pkgs,
  ...
}:
let
  _CONFIG_FILE = "props/gui/kitty.conf";
  dotfiles_mode = import ../editor/dotfiles_mode.nix { };
  fonts = import ./fonts.nix {
    inherit lib pkgs;
    inherit (config.fonts.fontconfig) defaultFonts;
  };
in
{
  # ファイル単位の symlink なので、同じ ~/.config/kitty/ に font.conf を置ける。
  # 既定は Nix store、Dev モード ON 時だけ checkout を指す（docs/howtouse/dotfiles-mode.md）。
  xdg.configFile."kitty/kitty.conf".source = config.lib.file.mkOutOfStoreSymlink (
    ((config.home.homeDirectory + "/") + dotfiles_mode.links_rel) + "/kitty"
  );
  # kitty.conf の include が読む。
  xdg.configFile."kitty/font.conf".text = "font_family ${fonts.terminal_font.name}\n";
  local.dotfiles_mode.kitty = [
    {
      name = "kitty";
      label = "kitty";
      store = "${../.. + "/${_CONFIG_FILE}"}";
      checkout_rel = _CONFIG_FILE;
      reload = "kitty";
      order = 40;
    }
  ];
}
