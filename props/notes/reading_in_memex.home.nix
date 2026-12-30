{ inputs, ... }:
{
  imports = [ inputs.memex-nix.homeModules.reading-in-memex ];
  services.reading-desk.inMemex = true;
}
