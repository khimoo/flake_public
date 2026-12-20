# Applies a module that needs one account's values to every account of the host whose plan selects rule.
# file is a NixOS module that also takes user, an entry of host.users with its home. Accounts differ in
# user, so it cannot be a module argument of the configuration.
rule: file:
{
  lib,
  host,
  selections,
  ...
}:
let
  accounts = builtins.filter (
    account: lib.elem rule (selections.${host.hostname}.users.${account.name} or [ ])
  ) host.users;
  module = import file;
  args = builtins.functionArgs module;
  moduleOf = user: {
    key = "${toString file}#${user.name}";
    _file = toString file;
    imports = [
      (
        if args ? user then
          lib.setFunctionArgs (a: module (a // { inherit user; })) (removeAttrs args [ "user" ])
        else
          throw "${toString file}: a module for accounts takes user; import it directly otherwise"
      )
    ];
  };
in
{
  key = "${toString file}#for-accounts";
  _file = toString file;
  imports = map moduleOf accounts;
  # Without an account the module would set nothing, for example when only the host selects the rule.
  assertions = [
    {
      assertion = accounts != [ ];
      message = "${host.hostname}: ${rule} configures accounts, so a user must select it, not only the host";
    }
  ];
}
