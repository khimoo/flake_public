# The Niri configuration and the Niri helpers.
{
  lib,
  pkgs,
  hosts,
  all,
  python,
  ...
}:
{
  # The KDL of every real user with Niri, read by the Niri of the flake input niri (docs/howtouse/niri.md).
  # Evaluation does not find an unknown node, a duplicate section or a bind that Niri cannot parse.
  niri-config = all "niri-config" (
    lib.concatMap (
      host:
      lib.mapAttrsToList (
        _: user:
        let
          generated = pkgs.writeText "generated.kdl" user.xdg.configFile."niri/generated.kdl".text;
          config = pkgs.writeText "config.kdl" (
            builtins.replaceStrings [ ''include "generated.kdl"'' ] [ ''include "${generated}"'' ] (
              builtins.readFile ../config.kdl
            )
          );
        in
        pkgs.runCommand "niri-config" { } ''
          ${lib.getExe host.programs.niri.package} validate -c ${config}
          touch "$out"
        ''
      ) (lib.filterAttrs (_: user: user.xdg.configFile ? "niri/generated.kdl") host.home-manager.users)
    ) hosts
  );

  niri-floating-toggle = python "niri-floating-toggle" ./floating-toggle.py {
    env.TOGGLE_FLOATING_SCRIPT = ../toggle-floating.py;
  };

  niri-ng-draft = python "niri-ng-draft" ./ng-draft.py { env.NG_DRAFT_SCRIPT = ../ng-draft.py; };

  niri-rotate = python "niri-rotate" ./rotate.py { env.NIRI_ROTATE_SCRIPT = ../rotate.py; };
}
