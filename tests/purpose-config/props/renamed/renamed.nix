# Shares its name with the rule renamed, but only the rule decoy names it.
{
  nixos =
    { }:
    {
      test.values = [ "decoy" ];
    };
}
