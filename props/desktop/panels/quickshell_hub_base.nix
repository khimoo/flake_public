# 部品: Quickshell ハブ（統合スタートメニュー兼通知ハブ）の QML と、ハブが呼ぶ補助スクリプト。
# ハブをどう起動するかは quickshell_hub（全画面の layer-shell）か niri_overlay（Niri のオーバーレイ）が決める。
# Home Manager を使わないユーザー（mase）は /etc/xdg/quickshell/hub/ を読み、
# Home Manager を使うユーザーは checkout の live symlink（~/.config/quickshell/hub）を読む。
# terminal_exec は、Terminal=true のアプリを端末の中で開くために HubContent.qml が呼ぶ xdg-terminal-exec を用意する。
{
  config,
  lib,
  pkgs,
}:
let
  _HUB_DIR = "modules/home-manager/gui/quickshell/hub";
  _HUB_FILES = [
    "qmldir"
    "Theme.qml"
    "Calc.js"
    "NotificationStore.qml"
    "NotificationPopups.qml"
    "RightColumn.qml"
    "HubContent.qml"
    "HubWindow.qml"
    "HubFloatingWindow.qml"
    "Launch.qml"
    "shell.qml"
    "overlay.qml"
  ];
  _CLIPHIST_STORE_SH = ''
    set -euo pipefail
    sentinel="''${XDG_RUNTIME_DIR:-/tmp}/qs-hub-secret-copy"
    if [ -f "$sentinel" ]; then
      now=$(date +%s)
      ts=$(cut -d. -f1 "$sentinel" 2>/dev/null || echo 0)
      if [ $((now - ts)) -le 3 ]; then
        cat >/dev/null
        exit 0
      fi
    fi
    exec cliphist store
  '';
  _CLIPHIST_COPY_SH = ''
    set -euo pipefail
    id="''${1:-}"
    [ -n "$id" ] || exit 1
    printf '%s\n' "$id" | cliphist decode | wl-copy
  '';
  _WEB_SEARCH_SH = ''
    set -euo pipefail
    query="''${1:-}"
    [ -n "$query" ] || exit 0
    if command -v zen-beta >/dev/null 2>&1; then
      exec zen-beta --search "$query"
    fi
    encoded=$(python3 -c 'import sys, urllib.parse; print(urllib.parse.quote_plus(sys.argv[1]))' "$query")
    exec xdg-open "https://www.google.com/search?q=''${encoded}"
  '';
  _HUB_RUN_SH = ''
    dir="''${XDG_CONFIG_HOME:-$HOME/.config}/quickshell/hub"
    [[ -e "$dir/$1" ]] || dir=/etc/xdg/quickshell/hub
    exec qs -p "$dir/$1"
  '';
  hubRun = pkgs.writeShellApplication {
    name = "qs-hub-run";
    runtimeInputs = [ pkgs.quickshell ];
    text = _HUB_RUN_SH;
  };
in
{
  needs = [ "nixos_system" ];
  public =
    { }:
    # qs-hub-run <ファイル名>: ハブの QML のうち、指定したファイルを起点に Quickshell を起動する。
    {
      run = hubRun;
    };
  nixos =
    { niri }:
    let
      vault_script = pkgs.writeText "hub-vault.py" (
        builtins.readFile ../../../modules/home-manager/gui/quickshell/hub-vault.py
      );
      vault_app = pkgs.writeShellApplication {
        name = "qs-hub-vault";
        runtimeInputs = [
          pkgs.python3
          pkgs.rbw
          pkgs.pinentry-qt
          pkgs.wl-clipboard
          pkgs.libnotify
        ];
        text = ''
          exec python3 ${vault_script} "$@"
        '';
      };
      clip_store = pkgs.writeShellApplication {
        name = "qs-hub-cliphist-store";
        runtimeInputs = [
          pkgs.cliphist
          pkgs.coreutils
        ];
        text = _CLIPHIST_STORE_SH;
      };
      clip_copy = pkgs.writeShellApplication {
        name = "qs-hub-cliphist-copy";
        runtimeInputs = [
          pkgs.cliphist
          pkgs.wl-clipboard
        ];
        text = _CLIPHIST_COPY_SH;
      };
      web_search = pkgs.writeShellApplication {
        name = "qs-hub-web-search";
        runtimeInputs = [
          pkgs.python3
          pkgs.xdg-utils
        ];
        text = _WEB_SEARCH_SH;
      };
    in
    {
      # Quickshell の UPower モジュールでバッテリー残量・充電状態を取得する（デスクトップでも無害）。
      services.upower.enable = true;
      environment.systemPackages = [
        pkgs.quickshell
        pkgs.cliphist
        pkgs.wl-clipboard
        pkgs.fd
        pkgs.rbw
        pkgs.pinentry-qt
        pkgs.brightnessctl
        pkgs.libnotify
        pkgs.xdg-utils
        pkgs.plemoljp-nf
        hubRun
        vault_app
        clip_store
        clip_copy
        web_search
        # niri は Niri のウィンドウ・ワークスペース・ログアウトをハブから操作するため依存として参照する。
        niri.package
      ];
      systemd.user.services.cliphist-watch = {
        description = "Clipboard history watcher (cliphist)";
        wantedBy = [ "graphical-session.target" ];
        partOf = [ "graphical-session.target" ];
        after = [ "graphical-session.target" ];
        enableDefaultPath = false;
        unitConfig = {
          ConditionEnvironment = "WAYLAND_DISPLAY";
        };
        serviceConfig = {
          ExecStart = "${lib.getExe' pkgs.wl-clipboard "wl-paste"} --type text --watch ${clip_store}/bin/qs-hub-cliphist-store";
          Restart = "on-failure";
          RestartSec = 2;
        };
      };
      environment.etc = lib.genAttrs' _HUB_FILES (
        name:
        lib.nameValuePair "xdg/quickshell/hub/${name}" {
          text = builtins.readFile (../../.. + "/modules/home-manager/gui/quickshell/hub/${name}");
        }
      );
    };
  home =
    { user, dotfiles_mode }:
    {
      # 既定は Nix store、Dev モード ON 時だけ checkout を指す（docs/howtouse/dotfiles-mode.md）。
      xdg.configFile."quickshell/hub".source =
        config.lib.file.mkOutOfStoreSymlink "${user.home}/${dotfiles_mode.links_rel}/quickshell";
    };
  writes =
    { niri_config, dotfiles_mode }:
    [
      # 画面共有（Zoom / Discord / OBS）中に通知ポップアップが映り込むのを防ぐ。
      {
        target = "niri_config";
        kwargs = {
          layer_rules = [
            ''
              layer-rule {
                  match namespace="^quickshell-hub-notifications$"
                  block-out-from "screencast"
              }''
          ];
        };
      }
      {
        target = "dotfiles_mode";
        kwargs = {
          name = "quickshell";
          label = "Hub";
          store = "${../../.. + "/${_HUB_DIR}"}";
          checkout_rel = _HUB_DIR;
          reload = "quickshell";
          order = 20;
        };
      }
    ];
}
