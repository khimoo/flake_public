{ inputs }:
{
  kind = "machine";
  nixos =
    { }:
    {
      imports = [
        inputs.nixos-wsl.nixosModules.default
        ../../hosts/nixos-work-wsl/isolation.nix
      ];
    };
}
