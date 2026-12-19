{
  lib,
  owner,
  user,
}:
let
  root = owner.agent_config_root;
in
if lib.hasPrefix "/" root || builtins.elem ".." (lib.splitString "/" root) then
  builtins.throw "agent_links: mutable checkouts must belong to this user's home directory"
else
  {
    root = "${user.home}/${root}";
  }
