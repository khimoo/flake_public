{
  config,
  lib,
  pkgs,
  ...
}:
let
  waylandFlags = "--enable-features=UseOzonePlatform --ozone-platform=wayland --enable-wayland-ime --wayland-text-input-version=3";
  waylandDesktop =
    app:
    pkgs.runCommand "modified-${app.desktop}" { } ''
      cp ${app.pkg}/share/applications/${app.desktop} $out
      if ! grep -q '^Exec=' $out; then
        echo "ERROR: No Exec= line found in ${app.desktop}" >&2
        exit 1
      fi
      sed -i 's|^Exec=.*|Exec=${app.bin} ${waylandFlags} %U|' $out
      if ! grep -q '^Exec=${app.bin}' $out; then
        echo "ERROR: sed replacement failed for ${app.desktop}" >&2
        exit 1
      fi
    '';
  check =
    app:
    if app.mime != [ ] && app.desktop == null then
      throw "mime を既定にするには desktop が要る"
    else if app.wayland && (app.desktop == null || app.bin == null) then
      throw "wayland = True には desktop と bin が要る"
    else
      app;
  apps = map check (lib.concatLists (builtins.attrValues config.local.gui_apps));
in
{
  # GUI アプリを入れる機能が、local.gui_apps.<機能の名前> に項目を足す。項目は機能の名前の順に並ぶ。
  options.local.gui_apps = lib.mkOption {
    default = { };
    type = lib.types.attrsOf (
      lib.types.listOf (
        lib.types.submodule {
          options = {
            pkg = lib.mkOption {
              type = lib.types.package;
            };
            desktop = lib.mkOption {
              type = lib.types.nullOr lib.types.str;
              default = null;
            };
            mime = lib.mkOption {
              type = lib.types.listOf lib.types.str;
              default = [ ];
            };
            wayland = lib.mkOption {
              type = lib.types.bool;
              default = false;
            };
            bin = lib.mkOption {
              type = lib.types.nullOr lib.types.str;
              default = null;
            };
          };
        }
      )
    );
  };
  config = {
    home.packages = map (app: app.pkg) apps;
    xdg.mimeApps.enable = true;
    # GNOME のスキーム解決には mimeapps.list の既定指定が必要（nixpkgs#301893）。
    xdg.mimeApps.defaultApplications = builtins.listToAttrs (
      lib.concatMap (
        app:
        map (mime: {
          name = mime;
          value = app.desktop;
        }) app.mime
      ) apps
    );
    home.file = builtins.listToAttrs (
      map (
        app: lib.nameValuePair ".local/share/applications/${app.desktop}" { source = waylandDesktop app; }
      ) (builtins.filter (app: app.wayland) apps)
    );
  };
}
