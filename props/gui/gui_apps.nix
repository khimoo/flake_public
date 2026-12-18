{ lib, pkgs }:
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
in
{
  accept =
    {
      pkg ? null,
      desktop ? null,
      mime ? [ ],
      wayland ? false,
      autostart ? false,
      bin ? null,
      name ? null,
      flags ? null,
      launched_elsewhere ? [ ],
    }:
    if (pkg == null) == !(launched_elsewhere != [ ]) then
      builtins.throw "pkg と launched_elsewhere はどちらか一方だけ指定する"
    else if (mime != [ ]) && (desktop == null) then
      builtins.throw "mime を既定にするには desktop が要る"
    else if wayland && ((desktop == null) || (bin == null)) then
      builtins.throw "wayland = True には desktop と bin が要る"
    else if autostart && ((name == null) || (bin == null)) then
      builtins.throw "autostart = True には name と bin が要る"
    else if (flags != null) && (!autostart) then
      builtins.throw "flags は autostart = True のときだけ使う"
    else
      {
        inherit
          pkg
          desktop
          mime
          wayland
          autostart
          bin
          name
          flags
          launched_elsewhere
          ;
      };
  home =
    { incoming }:
    let
      apps = map (w: w.value) (builtins.filter (w: w.value.pkg != null) incoming);
      # 別のコンポーネント（niri_overlay など）がログイン時に起動するアプリ。単一インスタンスのアプリが
      # 二重に起動すると後から起動した側が先の側に処理を渡して閉じるので、ここでは起動しない。
      elsewhere = lib.concatMap (w: w.value.launched_elsewhere) incoming;
    in
    {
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
