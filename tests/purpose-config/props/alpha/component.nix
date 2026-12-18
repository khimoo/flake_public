{
  nixos =
    { }:
    {
      test.values = [ "alpha" ];
    };
  home =
    { user }:
    {
      test.home = user.home;
    };
}
