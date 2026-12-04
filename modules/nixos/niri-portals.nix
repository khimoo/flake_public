{ lib, pkgs, ... }:
{
  # nixpkgs 26.11 の programs.niri は extraPortals に xdg-desktop-portal-gnome を、config.niri に
  # Secret = gnome-keyring を mkDefault なしで書く。リストの要素は外せず、文字列は衝突するので mkForce で置き換える。
  # COSMIC の画面共有は Niri が実装する ext-image-copy-capture で取り込むので、GNOME の portal は要らない。
  xdg.portal = {
    extraPortals = lib.mkForce [
      pkgs.xdg-desktop-portal-gtk
      pkgs.xdg-desktop-portal-cosmic
      pkgs.oo7-portal
    ];
    config.niri = lib.mkForce {
      default = "gtk";
      "org.freedesktop.impl.portal.FileChooser" = "cosmic";
      "org.freedesktop.impl.portal.ScreenCast" = "cosmic";
      "org.freedesktop.impl.portal.Screenshot" = "cosmic";
      "org.freedesktop.impl.portal.Secret" = "oo7-portal";
    };
  };
}
