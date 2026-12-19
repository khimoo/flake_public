# 目的: Google Compute Engine 上のヘッドレス NixOS VM（ssh と tailnet で接続し、ビルドやサービスを引き受ける）。
{ ... }:
{
  imports = [ ../../hosts/nixos-gce/hardware.nix ];
}
