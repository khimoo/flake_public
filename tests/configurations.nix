# The configurations the tests evaluate besides the real hosts. Their host files declare the same attributes as
# the real ones do and read the owner's values of tests/owner.nix.
#   fixtures: the hosts of tests/hosts, made from the real props
#   adapter:  the hosts of tests/adapter/hosts, made from the small props of tests/adapter/props
{
  inputs,
  owner ? import ./owner.nix,
}:
let
  inherit (inputs.nixpkgs) lib;
  hostsIn =
    directory:
    lib.mapAttrs' (file: _: lib.nameValuePair (lib.removeSuffix ".nix" file) (directory + "/${file}")) (
      lib.filterAttrs (file: type: type == "regular" && lib.hasSuffix ".nix" file) (
        builtins.readDir directory
      )
    );
  configure =
    directory:
    import ../lib/configurations.nix {
      inherit inputs owner;
      extraHosts = hostsIn directory;
    };
in
{
  fixtures = configure ./hosts;
  adapter = configure ./adapter/hosts;
}
