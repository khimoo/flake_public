# nixos-work-wsl の WSL の土台と、自宅への接続経路の拒否。利用目的の選び方によらず入る。
{ inputs, ... }:
{
  imports = [
    inputs.nixos-wsl.nixosModules.default
    ./isolation.nix
  ];
  wsl.enable = true;
  wsl.startMenuLaunchers = true;
}
