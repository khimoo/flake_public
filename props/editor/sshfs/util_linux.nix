{ lib, pkgs }:
{
  public =
    { }:
    {
      findmnt = lib.getExe' pkgs.util-linux "findmnt";
    };
}
