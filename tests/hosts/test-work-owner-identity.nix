{ ... }:
{
  imports = [ ../../hosts/nixos-work-wsl/isolation.nix ];
  users.users.test = {
    isNormalUser = true;
  };
}
