# alpha and beta both name a file component.nix, each the one beside its own DSL file.
{
  nixos =
    { }:
    {
      test.values = [ "beta" ];
    };
}
