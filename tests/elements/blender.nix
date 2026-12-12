{
  lib,
  pkgs,
  system,
  helpers,
  ...
}:
let
  inherit (helpers) inputs;
  desktop = inputs.self.nixosConfigurations.nixos-desktop;
  linuxOnly =
    name: derivation:
    if system != "x86_64-linux" then pkgs.runCommand "${name}-skipped" { } "touch $out" else derivation;

  fakeBlender = pkgs.runCommand "blender-fake" { version = "0"; } ''
    mkdir -p "$out/bin" "$out/share/applications"
    cat > "$out/bin/blender" <<'EOF'
    #!${pkgs.bash}/bin/bash
    record() { cat > "$STUB_DIR/$1.tmp"; mv "$STUB_DIR/$1.tmp" "$STUB_DIR/$1"; }
    printf '%s\0' "$@" | record blender.args
    env -0 | record blender.env
    echo -n $$ | record blender.pid
    case $STUB_BLENDER in
      wait) exec sleep 600 ;;
      stdin) cat >/dev/null ;;
      exit:*) exit "''${STUB_BLENDER#exit:}" ;;
    esac
    EOF
    chmod +x "$out/bin/blender"
    printf '[Desktop Entry]\nName=Blender\nExec=blender %%f\nType=Application\n' \
      > "$out/share/applications/blender.desktop"
  '';
  fakeGamemode = pkgs.writeTextFile {
    name = "gamemode-fake";
    destination = "/bin/gamemoded";
    executable = true;
    text = ''
      #!${pkgs.python3}/bin/python3
      import os, sys, time

      def record(name, text):
          path = os.path.join(os.environ["STUB_DIR"], name)
          with open(path + ".tmp", "w") as f:
              f.write(text)
          os.rename(path + ".tmp", path)

      if os.environ.get("STUB_GAMEMODED") == "fail":
          sys.exit(1)

      record("gamemoded.args", " ".join(sys.argv[1:]))
      record("gamemoded.pid", str(os.getpid()))
      if os.environ.get("STUB_GAMEMODED") == "once":
          sys.exit(0)
      while True:
          time.sleep(60)
    '';
  };
  launcherWithFakes = pkgs.callPackage ../../packages/blender-gpu-defaults {
    blender = fakeBlender;
    gamemode = fakeGamemode;
    util-linux = pkgs.writeShellScriptBin "setpriv" ''
      if [[ -p "$STUB_DIR/arm" ]]; then
        echo $$ > "$STUB_DIR/helper.pid"
        read -r -t 10 < "$STUB_DIR/arm" || exit 1
      fi
      exec ${lib.getExe' pkgs.util-linux "setpriv"} "$@"
    '';
  };
  blenderPackages = builtins.filter (
    p: lib.hasPrefix "blender-gpu-defaults-" (p.name or "")
  ) desktop.config.home-manager.users.pomu.home.packages;
  realBlender = builtins.head blenderPackages;
  cpuBoost = desktop.config.systemd.services.cpu-boost;
in
{
  # 起動ラッパーの Vulkan の既定、OpenGL の指定、GameMode の要求と終了を、偽の blender と gamemoded で確かめる。
  blender-launcher =
    (lib.lazyDerivation {
      derivation = linuxOnly "blender-launcher" (
        pkgs.runCommand "blender-launcher" { nativeBuildInputs = [ pkgs.python3 ]; } ''
          python ${../blender-launcher.py} ${launcherWithFakes}
          touch "$out"
        ''
      );
    })
    // {
      elements = [ "blender" ];
    };

  # Cycles の HIP の選択と、画質に関わる設定を変えないことを、偽の bpy で確かめる。
  blender-cycles-gpu =
    (lib.lazyDerivation {
      derivation = pkgs.runCommand "blender-cycles-gpu" { nativeBuildInputs = [ pkgs.python3 ]; } ''
        python ${../blender-cycles-gpu.py} ${../../packages/blender-gpu-defaults/scripts/startup/cycles_hip_gpu.py}
        touch "$out"
      '';
    })
    // {
      elements = [ "blender" ];
    };

  # 実物の Blender を GPU のない sandbox で動かし、起動時スクリプトが読まれ、CPU のシーンを CPU のまま残すことを確かめる。
  blender-gpu-fallback =
    (lib.lazyDerivation {
      derivation = linuxOnly "blender-gpu-fallback" (
        pkgs.runCommand "blender-gpu-fallback" { } ''
          export HOME=$TMPDIR
          ${realBlender}/bin/blender -b --factory-startup --python-expr '
          import bpy
          scene = bpy.context.scene
          scene.render.engine = "CYCLES"
          scene.cycles.samples = 7
          bpy.ops.wm.save_as_mainfile(filepath="scene.blend")
          '
          ${realBlender}/bin/blender -b scene.blend --python-expr '
          import sys, bpy
          scene = bpy.context.scene
          assert "cycles_hip_gpu" in sys.modules, "startup script was not loaded"
          assert scene.cycles.device == "CPU", scene.cycles.device
          assert scene.render.engine == "CYCLES", scene.render.engine
          assert scene.cycles.samples == 7, scene.cycles.samples
          assert not scene.render.use_persistent_data
          open("passed", "w").write("ok")
          '
          test -s passed
          touch "$out"
        ''
      );
    })
    // {
      elements = [ "blender" ];
      hosts = [ "nixos-desktop" ];
    };

  blender-contracts =
    (lib.lazyDerivation {
      derivation = linuxOnly "blender-contracts" (
        assert builtins.length blenderPackages == 1;
        assert builtins.elem "gamemode" desktop.config.users.users.pomu.extraGroups;
        assert desktop.config.programs.gamemode.enable;
        assert builtins.elem "multi-user.target" cpuBoost.wantedBy;
        assert cpuBoost.unitConfig.ConditionPathExists == "/sys/devices/system/cpu/cpufreq/boost";
        assert lib.hasInfix "echo 1 > /sys/devices/system/cpu/cpufreq/boost" cpuBoost.script;
        pkgs.runCommand "blender-contracts" { } ''
          echo "blender contracts passed" > "$out"
        ''
      );
    })
    // {
      elements = [
        "blender"
        "cpu_boost"
      ];
      hosts = [ "nixos-desktop" ];
    };
}
