# 目的: Google Compute Engine 上のヘッドレス NixOS VM（ssh と tailnet で接続し、ビルドやサービスを引き受ける）。
{
  kind = "machine";
  nixos =
    { }:
    {
      imports = [ ../../hosts/nixos-gce/hardware.nix ];
    };
}
