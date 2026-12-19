# WSL が既定でログインするアカウントは、このホストを管理するアカウント（etc_nixos_link を選んだアカウント）。
{
  lib,
  host,
  selections,
  ...
}:
let
  admins = builtins.attrNames (
    lib.filterAttrs (_: lib.elem "etc_nixos_link") (selections.${host.hostname} or { })
  );
in
if builtins.length admins != 1 then
  throw "wsl_default_user: host ${host.hostname} needs exactly one user with etc_nixos_link, found ${
    if admins == [ ] then "none" else builtins.concatStringsSep ", " admins
  }"
else
  {
    wsl.defaultUser = builtins.head admins;
  }
