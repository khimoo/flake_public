# The file of the rule renamed, whose name differs from this file's.
{
  nixos =
    { }:
    {
      imports = [ ./helper.nix ];
      test.values = [ "implementation" ];
    };
}
