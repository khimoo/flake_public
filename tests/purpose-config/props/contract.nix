# Two components that need one module both require this component, which imports it once.
{ inputs }:
{
  nixos =
    { }:
    {
      imports = [ inputs.contract.nixosModules.shared ];
    };
}
