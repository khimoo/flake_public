{ host, user, ... }:
{
  systemd.tmpfiles.rules = [ "d ${dirOf host.minecraft_repo} 0755 ${user.name} users -" ];
}
