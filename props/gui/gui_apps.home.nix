{
  config,
  lib,
  pkgs,
  ...
}:
let
  guiGpu = config.local.gui_gpu;
  wrap = import ./gui_wrapper.nix { inherit lib pkgs; };
  # gpu を最初に調べ、GPU が1枚のホストでも書き忘れで評価を止める。
  check =
    app:
    if app.gpu != "main" && app.external then
      throw "gui_apps: external のアプリ（${app.pkg.name}）は gpu = \"main\" だけを使える"
    else if app.mime != [ ] && app.desktop == null then
      throw "gui_apps: mime を既定にするには desktop が要る（${app.pkg.name}）"
    else if (app.wayland || app.chromium) && app.bin == null then
      throw "gui_apps: wayland と chromium には bin が要る（${app.pkg.name}）"
    else
      app;
  apps = map check (lib.concatLists (builtins.attrValues config.local.gui_apps));
  installed =
    app:
    let
      wrapped = wrap { inherit app guiGpu; };
    in
    if guiGpu == null && (app.external || !app.wayland) then
      app.pkg
    else if app.external then
      lib.hiPrio wrapped
    else
      wrapped;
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
            # GPU が2枚のホストで描く GPU。main は計算とゲームの GPU、compositor は Niri の GPU。
            gpu = lib.mkOption {
              type = lib.types.enum [
                "main"
                "compositor"
              ];
            };
            desktop = lib.mkOption {
              type = lib.types.nullOr lib.types.str;
              default = null;
            };
            mime = lib.mkOption {
              type = lib.types.listOf lib.types.str;
              default = [ ];
            };
            # Wayland の引数を足す Chromium・Electron・CEF のアプリ。
            wayland = lib.mkOption {
              type = lib.types.bool;
              default = false;
            };
            # nixpkgs が NIXOS_OZONE_WL で Wayland の引数を足す Chromium・Electron のアプリ。
            chromium = lib.mkOption {
              type = lib.types.bool;
              default = false;
            };
            # wayland と chromium の引数を足す実行ファイル。
            bin = lib.mkOption {
              type = lib.types.nullOr lib.types.str;
              default = null;
            };
            # programs.* のモジュールが入れるパッケージ。GPU が2枚のホストでは、包んだものを優先して重ねる。
            external = lib.mkOption {
              type = lib.types.bool;
              default = false;
            };
          };
        }
      )
    );
  };
  # GPU が2枚のホストで、アプリに GPU を選ばせる値（gui_apps_use_gpu）。
  options.local.gui_gpu = lib.mkOption {
    default = null;
    type = lib.types.nullOr (
      lib.types.submodule {
        options = lib.genAttrs [ "mainRenderNode" "mainGpuId" "compositorRenderNode" ] (
          _: lib.mkOption { type = lib.types.str; }
        );
      }
    );
  };
  # local.gui_apps の項目と、それがホームに入るパッケージ（installed）。
  options.local.gui_packages = lib.mkOption {
    internal = true;
    readOnly = true;
    type = lib.types.listOf lib.types.raw;
  };
  config = {
    local.gui_packages = map (app: app // { installed = installed app; }) apps;
    home.packages = lib.unique (
      map installed (builtins.filter (app: !app.external || guiGpu != null) apps)
    );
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
  };
}
