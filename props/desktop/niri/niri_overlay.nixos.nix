# 道具: キー 1 回で開閉する Niri のオーバーレイ（khimoo/niri の overlay ブランチ）。
# モニターごとに通常のワークスペースとは別の横スクロールの列を持ち、Quickshell ハブ、Thunderbird、Discord、Slack、
# 下書き、TwinDesk、Media Pinboard のウィンドウを置く（docs/howtouse/overlay.md）。
# 通知は同じハブのプロセスが受け、オーバーレイを閉じていても右上にポップアップを出す。
# 全画面の layer-shell のハブ（quickshell_hub）に戻すときは、desktop.dsl の niri_overlay を quickshell_hub に替える。
{ pkgs, inputs, ... }:
let
  quickshell_hub_base = import ../panels/quickshell_hub_base.nix { inherit pkgs; };
in
{
  environment.systemPackages = [
    inputs.qml-media-pinboard.packages.${pkgs.stdenv.hostPlatform.system}.default
  ];
  systemd.user.services.quickshell-overlay-hub = {
    description = "Quickshell hub and notifications in the Niri overlay";
    wantedBy = [ "graphical-session.target" ];
    partOf = [ "graphical-session.target" ];
    after = [ "graphical-session.target" ];
    # ハブから開くアプリはセッション本来の PATH（per-user パッケージを含む）から探す。
    enableDefaultPath = false;
    unitConfig = {
      ConditionEnvironment = "WAYLAND_DISPLAY";
    };
    serviceConfig = {
      ExecStart = "${quickshell_hub_base.run}/bin/qs-hub-run overlay.qml";
      Restart = "on-failure";
      RestartSec = 2;
    };
  };
}
