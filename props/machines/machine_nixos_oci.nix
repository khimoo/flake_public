# 目的: Oracle Cloud（OCI）の Always Free の Ampere A1（aarch64）上のヘッドレス NixOS VM（ssh と tailnet で接続し、サービスを引き受ける）。
{
  kind = "machine";
  nixos =
    { }:
    {
      imports = [ ../../hosts/nixos-oci/hardware.nix ];
    };
}
