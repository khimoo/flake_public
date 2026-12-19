# The generated keyd configuration.
{
  lib,
  pkgs,
  hosts,
  ...
}:
{
  # keyd reads every generated keyboard file. Evaluation does not find a toggle to an absent layer; keyd
  # finds it only after the switch, and then stops remapping the keyboard.
  keyd-config = pkgs.runCommand "keyd-config" { nativeBuildInputs = [ pkgs.keyd ]; } ''
    ${lib.concatMapStrings (text: "keyd check ${pkgs.writeText "keyd.conf" text}\n") (
      lib.unique (
        lib.concatMap (
          host:
          lib.mapAttrsToList (_: file: file.text) (
            lib.filterAttrs (
              name: _: lib.hasPrefix "keyd/" name && lib.hasSuffix ".conf" name
            ) host.environment.etc
          )
        ) hosts
      )
    )}
    touch "$out"
  '';
}
