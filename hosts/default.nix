# hosts/<名前>/default.nix を持つディレクトリが、同じ名前の NixOS 構成になる。
{ inputs, plan }:
let
  inherit (inputs.nixpkgs) lib;

  mkHost =
    name:
    lib.nixosSystem {
      specialArgs = { inherit inputs; };
      modules = [
        ./common.nix
        ./${name}
        (plan.nixos name)
      ];
    };

  isHost = name: type: type == "directory" && builtins.pathExists ./${name}/default.nix;
in
lib.mapAttrs (name: _: mkHost name) (lib.filterAttrs isHost (builtins.readDir ./.))
