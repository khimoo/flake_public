# 持ち主の値（hosts/owner.nix）を、選ばれたモジュールが読める option として宣言する。
# adapter がホストごとに値をセットするため、default は option 単体でも成り立つ shared の値になる。
{ lib, ... }:
{
  options.local.owner = lib.mkOption {
    type = lib.types.attrsOf lib.types.anything;
    default = import ./owner.nix;
    description = ''
      The repository owner's values from hosts/owner.nix (git identity, SSH public keys,
      secret destinations, cache coordinates, ...). Only components whose purpose is
      selected read them, and they reach the accounts that select them.
    '';
  };
}