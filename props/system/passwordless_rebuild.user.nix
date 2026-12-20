{ user, ... }:
{
  security.sudo.extraRules = [
    {
      users = [ user.name ];
      commands = [
        {
          command = "/run/current-system/sw/bin/nixos-rebuild";
          options = [ "NOPASSWD" ];
        }
      ];
    }
  ];
}
