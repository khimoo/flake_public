{ pkgs }:
{
  cli = pkgs.callPackage ../../projects/gpu-queue { };
}
