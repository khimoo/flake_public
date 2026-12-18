# 手段: aarch64-linux のプログラムを QEMU（binfmt）で動かし、aarch64 のホスト（nixos-oci）の構成を評価・ビルドできるようにする。
# purposes はホストの system で自分をビルドするので、aarch64 のホストを評価するだけでも aarch64 のビルドが要る。
# emulatedSystems を有効にすると、NixOS が nix の extra-platforms にも aarch64-linux を足す。
{
  needs = [
    "x86_64_linux"
    "nixos_system"
  ];
  nixos =
    { }:
    {
      boot.binfmt.emulatedSystems = [ "aarch64-linux" ];
    };
}
