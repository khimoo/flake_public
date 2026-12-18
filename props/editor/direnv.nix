{ lib }:
{
  home =
    { incoming }:
    {
      programs.direnv = {
        enable = true;
        nix-direnv.enable = true;
      }
      // lib.optionalAttrs (incoming != [ ]) {
        stdlib = lib.concatStringsSep "\n" (map (w: w.value) incoming);
      };
    };
}
