{ config, lib, ... }:
let
  zen_browser = import ./zen_browser.nix { };
in
let
  http = config.local.web_browsing.http_desktop;
  http_desktop = if http != null then http else zen_browser.desktop;
  defaults = builtins.listToAttrs (
    map
      (mime: {
        name = mime;
        value = zen_browser.desktop;
      })
      [
        "text/html"
        "text/xml"
        "application/xhtml+xml"
        "x-scheme-handler/about"
      ]
  );
  defaults' =
    defaults
    // builtins.listToAttrs (
      map
        (scheme: {
          name = "x-scheme-handler/" + scheme;
          value = http_desktop;
        })
        [
          "http"
          "https"
        ]
    );
in
{
  # http と https を開く desktop ファイル。書けるのは1つの機能だけで、無ければ Zen が開く。
  options.local.web_browsing.http_desktop = lib.mkOption {
    type = lib.types.nullOr (lib.types.uniq lib.types.str);
    default = null;
  };
  config.xdg.mimeApps.defaultApplications = defaults';
}
