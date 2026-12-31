# 目的: GUI のアプリを使う。フォントは fonts が選び、ここでは Home Manager のフォント設定に出す。
{
  config,
  lib,
  pkgs,
  ...
}:
let
  fonts = import ./fonts.nix {
    inherit lib pkgs;
    inherit (config.fonts.fontconfig) defaultFonts;
  };
in
{
  home.packages = fonts.packages;
  fonts.fontconfig.configFile.japanese-families = {
    enable = true;
    priority = 53;
    text = fonts.rejectFonts;
  };
  fonts.fontconfig.configFile.aliases = {
    enable = true;
    priority = 53;
    settings = {
      description = "Set system-ui and missing serif/monospace font aliases";
      alias = map (
        family:
        let
          rule = fonts.aliases.${family};
        in
        {
          inherit family;
          "@binding" = rule.binding;
        }
        // lib.optionalAttrs (rule ? prefer) { prefer.family = rule.prefer; }
        // lib.optionalAttrs (rule ? accept) { accept.family = rule.accept; }
      ) fonts.alias_order;
    };
  };
}
