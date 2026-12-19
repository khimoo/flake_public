# The local adapter (lib/configurations.nix): how each user's plan becomes modules of the host's NixOS and
# of that user's Home Manager. The DSL and the meaning of its requirements belong to the purposes flake and
# are not tested here. The adapter's rejections are cases of tests/rejections.nix.
{
  lib,
  pkgs,
  adapter,
  holds,
  ...
}:
let
  plan = adapter.hostPlan "pair" "x86_64-linux";
  options =
    { lib, ... }:
    {
      options.assertions = lib.mkOption {
        type = lib.types.listOf lib.types.attrs;
        default = [ ];
      };
      options.test = lib.genAttrs [ "values" "words" ] (
        _:
        lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ ];
        }
      );
    };
  evaluate =
    module:
    (lib.evalModules {
      specialArgs = plan.args // {
        inherit pkgs;
      };
      modules = [
        options
        module
      ];
    }).config;
  host = evaluate plan.nixos;
  alice = evaluate plan.homes.alice;
  bob = evaluate plan.homes.bob;
  count = value: lib.count (v: v == value);
in
{
  adapter-wiring = holds "adapter-wiring" {
    "a .nixos.nix file enters the host once, however many users select it" =
      count "shared" host.test.values == 1;
    "a .user.nix file enters the host once for each user who selects it, with that user's values" =
      count "alice" host.test.values == 1 && count "bob" host.test.values == 1;
    "a .home.nix file enters only the homes of the users who select it" =
      builtins.elem "own:alice" alice.test.words && !builtins.elem "own:bob" bob.test.words;
    "a home. requirement reaches only the home of the user who selects it" =
      builtins.elem "fact" alice.test.words && !builtins.elem "fact" bob.test.words;
    "a nixos. requirement of several users enters the host once" = count "fact" host.test.values == 1;
  };
}
