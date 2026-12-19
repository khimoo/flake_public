{ lib, pkgs }:
{
  command = lib.getExe' pkgs.firefox "firefox";
  desktop = "firefox.desktop";
}
