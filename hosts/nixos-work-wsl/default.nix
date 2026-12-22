# nixos-work-wsl: このマシンの値とアカウント。利用目的の選択は hosts/purposes.dsl。
# 会社 PC の隔離は ./isolation.nix の検査が守る。
{
  lib,
  ...
}:
{
  imports = [
    ./hardware.nix
    ./isolation.nix
  ];

  networking.hostName = "nixos-work-wsl";
  system.stateVersion = "26.05";

  users.users.nixos = {
    isNormalUser = true;
    description = "nixos";
  };

  home-manager.users.nixos.home.stateVersion = lib.mkDefault "26.05";
}