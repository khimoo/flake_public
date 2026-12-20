# Finds the configuration that holds a concrete path of a host. The options of a Home Manager user are
# options of that user's own configuration, and a host that is only a home has no NixOS around it.
{ flake, host }:
let
  inherit (flake.inputs.nixpkgs) lib;
  configs = flake.lib.configurationsFor builtins.currentSystem;
  nixos = configs.nixosConfigurations.${host} or null;
  standalone = configs.homeConfigurations.${host} or null;
  homeOf =
    user:
    if nixos != null then
      nixos.options.home-manager.users.valueMeta.attrs.${user}.configuration or null
    else if standalone != null && standalone.config.home.username == user then
      standalone
    else
      null;
in
# Returns { configuration; path; }: the configuration, or null when the host has none there, and the path in it.
path:
if
  lib.take 2 path == [
    "home-manager"
    "users"
  ]
  && builtins.length path > 2
then
  {
    configuration = homeOf (builtins.elemAt path 2);
    path = lib.drop 3 path;
  }
else
  {
    configuration = nixos;
    inherit path;
  }
