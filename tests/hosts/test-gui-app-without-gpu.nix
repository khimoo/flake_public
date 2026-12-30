{ pkgs, ... }:
{
  users.users.test = {
    isNormalUser = true;
  };
  home-manager.users.test.local.gui_apps.test = [ { pkg = pkgs.hello; } ];
}
