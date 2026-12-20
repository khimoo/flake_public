# nixos-work-wsl が動く WSL の土台。
{ inputs, ... }:
{
  imports = [ inputs.nixos-wsl.nixosModules.default ];
  wsl.enable = true;
}
