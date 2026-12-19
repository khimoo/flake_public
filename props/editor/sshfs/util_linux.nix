{ lib, pkgs }:
{
  findmnt = lib.getExe' pkgs.util-linux "findmnt";
}
