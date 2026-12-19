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
  autostartCommand =
    app:
    let
      flags = builtins.concatStringsSep " " (
        lib.optional app.wayland waylandFlags ++ lib.optional (app.flags != null) app.flags
      );
    in
    "${app.pkg}/bin/${app.bin}${lib.optionalString (flags != "") " ${flags}"}";
  check =
    app:
    if (app.pkg == null) == (app.launched_elsewhere == [ ]) then
      throw "pkg と launched_elsewhere はどちらか一方だけ指定する"
    else if app.mime != [ ] && app.desktop == null then
      throw "mime を既定にするには desktop が要る"
    else if app.wayland && (app.desktop == null || app.bin == null) then
      throw "wayland = True には desktop と bin が要る"
    else if app.autostart && (app.name == null || app.bin == null) then
      throw "autostart = True には name と bin が要る"
    else if app.flags != null && !app.autostart then
      throw "flags は autostart = True のときだけ使う"
    else
      app;
  entries = map check (lib.concatLists (builtins.attrValues config.local.gui_apps));
  apps = builtins.filter (app: app.pkg != null) entries;
  # 別のコンポーネント（niri_overlay など）がログイン時に起動するアプリ。単一インスタンスのアプリが
  # 二重に起動すると後から起動した側が先の側に処理を渡して閉じるので、ここでは起動しない。
  elsewhere = lib.concatMap (app: app.launched_elsewhere) entries;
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
              type = lib.types.nullOr lib.types.package;
              default = null;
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
            autostart = lib.mkOption {
              type = lib.types.bool;
              default = false;
            };
            bin = lib.mkOption {
              type = lib.types.nullOr lib.types.str;
              default = null;
            };
            name = lib.mkOption {
              type = lib.types.nullOr lib.types.str;
              default = null;
            };
            flags = lib.mkOption {
              type = lib.types.nullOr lib.types.str;
              default = null;
            };
            launched_elsewhere = lib.mkOption {
              type = lib.types.listOf lib.types.str;
              default = [ ];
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
    # systemd.user.services にすると nixos-rebuild switch のたびに sd-switch が介入するため、
    # XDG Autostart でログイン時に 1 回だけ起動する（docs/architecture/default-apps.md）。
    xdg.configFile = builtins.listToAttrs (
      map (
        app:
        lib.nameValuePair "autostart/${app.name}.desktop" {
          text = ''
            [Desktop Entry]
            Type=Application
            Name=${app.name}
            Exec=${autostartCommand app}
            X-GNOME-Autostart-enabled=true
          '';
        }
      ) (builtins.filter (app: app.autostart && !builtins.elem app.name elsewhere) apps)
    );
  };
}
