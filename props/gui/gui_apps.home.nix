{
  config,
  lib,
  pkgs,
  ...
}:
let
  guiGpu = config.local.gui_gpu;
  wrap = import ./gui_wrapper.nix { inherit lib pkgs; };
  check =
    app:
    builtins.seq app.gpu (
      if app.external && app.gpu != "main" then
        throw "gui_apps: external のアプリ（${app.pkg.name}）は gpu = \"main\" だけを使える"
      else if app.mime != [ ] && app.desktop == null then
        throw "gui_apps: mime を既定にするには desktop が要る（${app.pkg.name}）"
      else if (app.wayland || app.chromium) && app.bin == null then
        throw "gui_apps: wayland と chromium には bin が要る（${app.pkg.name}）"
      else
        app
    );
  apps = map check (builtins.attrValues config.local.gui_apps);
  installed =
    app:
    let
      wrapped = wrap {
        inherit app guiGpu;
        imeOnX11 = config.local.gui_ime_on_x11;
      };
    in
    if guiGpu == null && (app.external || !app.wayland) then
      app.pkg
    else if app.external then
      lib.hiPrio wrapped
    else
      wrapped;
in
{
  # GUI アプリを入れる機能が、local.gui_apps.<アプリの名前> に項目を足す。
  options.local.gui_apps = lib.mkOption {
    default = { };
    type = lib.types.attrsOf (
      lib.types.submodule {
        options = {
          pkg = lib.mkOption {
            type = lib.types.package;
          };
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
          wayland = lib.mkOption {
            type = lib.types.bool;
            default = false;
          };
          chromium = lib.mkOption {
            type = lib.types.bool;
            default = false;
          };
          bin = lib.mkOption {
            type = lib.types.nullOr lib.types.str;
            default = null;
          };
          external = lib.mkOption {
            type = lib.types.bool;
            default = false;
          };
        };
      }
    );
  };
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
  options.local.gui_ime_on_x11 = lib.mkOption {
    type = lib.types.bool;
    default = false;
    description = "wayland = true のアプリを X11 で動かし、XIM で fcitx5 につなぐ。IME のプロトコル（text-input-v3）が無い Wayland の画面で使う";
  };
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
    xdg.mimeApps.defaultApplications = lib.zipAttrsWith (
      mime: desktops:
      if lib.length desktops > 1 then
        throw "gui_apps: ${mime} を既定で開くアプリが複数ある（${lib.concatStringsSep "、" desktops}）"
      else
        lib.head desktops
    ) (map (app: lib.genAttrs app.mime (_: app.desktop)) apps);
  };
}
