{
  lib,
  root,
  home,
}:
if lib.hasPrefix "/" root || builtins.elem ".." (lib.splitString "/" root) then
  builtins.throw "agent_links: mutable checkouts must belong to this user's home directory"
else
  {
    root = "${home}/${root}";
  }
