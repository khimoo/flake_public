{ lib, ... }:
{
  # The DSL selects rules for alice, carol and bob only, so unmanaged gets an account and no home.
  users.users = lib.genAttrs [ "alice" "carol" "bob" "unmanaged" ] (
    _: { isNormalUser = true; }
  );
}