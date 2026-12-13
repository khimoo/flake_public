{
  lib,
  pkgs,
  helpers,
  ...
}:
let
  inherit (helpers) inputs hasLauncher;
  desktopUser = inputs.self.nixosConfigurations.nixos-desktop.config.home-manager.users.pomu;
  spinUser = inputs.self.nixosConfigurations.nixos-spin713.config.home-manager.users.pomu;
  wslUser = inputs.self.nixosConfigurations.nixos-work-wsl.config.home-manager.users.nixos;
  ociUser = inputs.self.nixosConfigurations.nixos-oci.config.home-manager.users.pomu;
in
{
  gemini-decisions =
    (lib.lazyDerivation {
      derivation = (
        assert hasLauncher desktopUser "gemini-decide";
        assert hasLauncher spinUser "gemini-decide";
        assert !(hasLauncher wslUser "gemini-decide");
        assert !(hasLauncher ociUser "gemini-decide");
        pkgs.runCommand "gemini-decisions" {
          nativeBuildInputs = [ pkgs.python3 ];
          GEMINI_DECIDE_UNDER_TEST = ../.. + "/modules/home-manager/dev/gemini-decide.py";
        } ''
          python3 ${../gemini-decide.py}
          touch "$out"
        ''
      );
    })
    // {
      elements = [ "gemini_decisions" ];
      hosts = [
        "nixos-desktop"
        "nixos-spin713"
      ];
    };
}
