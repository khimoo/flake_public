# The standalone home of this fixture (mkDarwinHome in tests/configurations.nix) has no account to
# derive the user from, so it names the user and its home itself.
{
  home.username = "test";
  home.homeDirectory = "/Users/test";
  home.stateVersion = "25.11";
}