{ user, ... }:
{
  users.users.${user.name}.extraGroups = [ "audio" ];
}
