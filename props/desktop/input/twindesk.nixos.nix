# 上流 v3.2.1 の nixosModules.default は services.udev.extraRules に GROUP="input" を書くが、
# 同じ 99-local.rules の後ろに並ぶ hardware.uinput.enable の GROUP="uinput" に上書きされる。
# := で最終代入し、setgid input の twindesk-linuxhelper が /dev/uinput を開けるようにする。
{ pkgs, inputs, ... }:
let
  _twindesk_pkg =
    { }:
    (pkgs.callPackage ./twindesk {
      twindesk = inputs.twindesk.packages.${pkgs.stdenv.hostPlatform.system}.default;
    });
in
{
  imports = [ inputs.twindesk.nixosModules.default ];
  programs.twindesk.package = _twindesk_pkg { };
  services.udev.extraRules = ''
    KERNEL=="uinput", SUBSYSTEM=="misc", GROUP:="input", MODE="0660", OPTIONS+="static_node=uinput"
  '';
  # TwinDesk の仮想入力デバイス（linux-helper/src/wl.c）を keyd が掴むと、
  # 注入したクリックが keyd virtual pointer から再出力され、TwinDesk 自身がローカルクリック
  # （takeBack）と誤認して遠隔操作を終了してしまう（キー入力も二重変換になる）ため除外する。
  local.keyd.twindesk = [
    {
      exclude_default_ids = [
        "1209:7d01"
        "1209:7d02"
      ];
    }
  ];
}
