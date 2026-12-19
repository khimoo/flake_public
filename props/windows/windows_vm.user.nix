{ user, ... }:
{
  users.users.${user.name}.extraGroups = [ "libvirtd" ];
}
