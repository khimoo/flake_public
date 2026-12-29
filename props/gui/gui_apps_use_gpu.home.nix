# 目的: 計算とゲームの GPU（main）と Niri の GPU（compositor）に、GUI アプリを local.gui_apps の gpu どおりに分ける。
mainGpuDevice: mainGpuId: compositorGpuDevice:
{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (import ../system/failure_notify.nix { }) on_failure;
  renderNode = device: "/dev/dri/by-path/pci-${baseNameOf device}-render";
  mainRenderNode = renderNode mainGpuDevice;
  compositorRenderNode = renderNode compositorGpuDevice;
  # 端末と入力メソッドは、セッションの DRI_PRIME のままで動かす。
  # 端末を包むと、中で起動したプロセスにも GPU の指定が伝わる。
  # programs.anki は、アドオンを組み込んだパッケージを option に出さないので包めない。
  sessionPackages = [
    "kitty"
    "fcitx5-with-addons"
    "anki-with-addons"
  ]
  ++ map (name: "${name}.desktop") (builtins.attrNames config.xdg.desktopEntries);
  auditConfig = pkgs.writeText "gpu-audit.json" (
    builtins.toJSON {
      main_render = mainRenderNode;
      compositor_render = compositorRenderNode;
      allowed_packages = map (app: lib.getName app.pkg) (
        builtins.filter (app: app.gpu == "compositor") config.local.gui_packages
      );
      allowed_programs = [
        "niri"
        "Xwayland"
        "xwayland-satellite"
        "xdg-desktop-portal"
        "xdg-desktop-portal-cosmic"
        "xdg-desktop-portal-gtk"
        "xdg-desktop-portal-gnome"
        "llama-server"
      ];
    }
  );
in
{
  options.local.gui_gpu_profile_check = lib.mkOption {
    internal = true;
    readOnly = true;
    type = lib.types.package;
  };
  config = {
    local.gui_gpu = { inherit mainRenderNode mainGpuId compositorRenderNode; };
    local.gui_gpu_profile_check = import ./gui_profile_check.nix { inherit lib pkgs; } {
      packages = builtins.filter (
        pkg: !(builtins.elem (lib.getName pkg) sessionPackages)
      ) config.home.packages;
      approved = lib.concatMap (
        app: [ app.installed ] ++ lib.optional app.external app.pkg
      ) config.local.gui_packages;
    };
    home.extraBuilderCommands = ''
      test -e ${config.local.gui_gpu_profile_check}
    '';

    local.niri_config.gui_apps_use_gpu = [
      { debug = [ "render-drm-device \"${compositorRenderNode}\"" ]; }
    ];
    systemd.user.sessionVariables = {
      # ! は、Vulkan のアプリからほかの GPU を隠す。llama.cpp は、見えている GPU の全部にモデルを分けて載せる。
      DRI_PRIME = "${mainGpuId}!";
      QTWEBENGINE_CHROMIUM_FLAGS = "--render-node-override=${mainRenderNode}";
    };
    programs.brave.commandLineArgs = lib.mkIf config.programs.brave.enable [
      "--render-node-override=${mainRenderNode}"
    ];

    # ビルドの検査が見つけられないアプリ（システムのパッケージ、nix run、FHS 環境）を、実行中に見つける。
    systemd.user.services.gui-gpu-audit = {
      Unit = {
        Description = "Niri の GPU で描いている、登録していないアプリを通知する";
        OnFailure = on_failure;
      };
      Service = {
        Type = "oneshot";
        ExecStart = lib.escapeShellArgs [
          (lib.getExe pkgs.python3)
          ./gpu-audit.py
          "--config=${auditConfig}"
          "--state-file=%t/gui-gpu-audit.json"
          "--notify-send=${lib.getExe' pkgs.libnotify "notify-send"}"
        ];
      };
    };
    systemd.user.timers.gui-gpu-audit = {
      Unit = {
        Description = "Niri の GPU で描いているアプリを調べる";
        PartOf = [ "graphical-session.target" ];
      };
      Timer = {
        OnStartupSec = "2m";
        OnUnitActiveSec = "2m";
      };
      Install.WantedBy = [ "graphical-session.target" ];
    };
  };
}
