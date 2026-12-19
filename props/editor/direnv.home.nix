{ config, lib, ... }:
let
  stdlib = lib.concatLists (builtins.attrValues config.local.direnv.stdlib);
in
{
  # direnv の stdlib に足す関数。キーは足す機能の名前で、その名前の順に並べる（direnv_on_sshfs など）。
  options.local.direnv.stdlib = lib.mkOption {
    type = lib.types.attrsOf (lib.types.listOf lib.types.str);
    default = { };
  };
  config.programs.direnv = {
    enable = true;
    nix-direnv.enable = true;
  }
  // lib.optionalAttrs (stdlib != [ ]) {
    stdlib = lib.concatStringsSep "\n" stdlib;
  };
}
