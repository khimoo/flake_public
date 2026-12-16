{
  lib,
  pkgs,
  system,
  helpers,
  ...
}:
let
  inherit (helpers) inputs;
  desktop = inputs.self.nixosConfigurations.nixos-desktop.config;
  gamemodeIni = builtins.readFile desktop.environment.etc."gamemode.ini".source;
  extraPkgNames = map (p: p.pname or p.name) desktop.programs.steam.extraPackages;
in
{
  steam-contracts =
    (lib.lazyDerivation {
      derivation = (
        if system != "x86_64-linux" then
          pkgs.runCommand "steam-contracts-skipped" { } "touch $out"
        else
          assert desktop.programs.steam.enable;
          assert desktop.programs.gamemode.enable;
          assert desktop.home-manager.users.pomu.systemd.user.services.gpu-queue.Service.KillMode == "control-group";
          assert desktop.home-manager.users.pomu.home.file ? ".hermes/plugins/plamo-translate";
          assert desktop.home-manager.users.pomu.home.activation ? plamoTranslate;
          assert desktop.programs.gamescope.enable;
          assert desktop.programs.gamescope.capSysNice;
          assert desktop.programs.gamescope.enableWsi;
          assert builtins.elem "gamemode" desktop.users.users.pomu.extraGroups;
          assert builtins.elem "ntsync" desktop.boot.kernelModules;
          assert lib.hasInfix ''KERNEL=="ntsync", MODE="0666"'' desktop.services.udev.extraRules;
          assert builtins.elem "gamemode" extraPkgNames;
          assert builtins.elem "mangohud" extraPkgNames;
          assert builtins.elem "numactl" extraPkgNames;
          assert lib.hasInfix "renice=10" gamemodeIni;
          assert lib.hasInfix "gpu_device=1" gamemodeIni;
          assert lib.hasInfix "amd_performance_level=high" gamemodeIni;
          assert lib.hasInfix "pin_cores=0-7,16-23" gamemodeIni;
          pkgs.runCommand "steam-contracts" { } ''
            echo "steam contracts passed" > "$out"
          ''
      );
    })
    // {
      elements = [
        "gamemode"
        "gpu_queue"
        "translate_hermes"
        "steam"
      ];
      hosts = [ "nixos-desktop" ];
    };
}
