# 上流 v3.3.5 の nixosModules.default は services.udev.extraRules に GROUP="input" を書くが、
# 同じ 99-local.rules の後ろに並ぶ hardware.uinput.enable の GROUP="uinput" に上書きされる。
# := で最終代入し、setgid input の twindesk-linuxhelper が /dev/uinput を開けるようにする。
{ inputs, ... }:
{
  imports = [ inputs.twindesk.nixosModules.default ];
  services.udev.extraRules = ''
    KERNEL=="uinput", SUBSYSTEM=="misc", GROUP:="input", MODE="0660", OPTIONS+="static_node=uinput"
  '';
}
