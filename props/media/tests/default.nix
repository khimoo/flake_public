# The Blender launcher and startup script, and the Minecraft hooks.
{
  lib,
  pkgs,
  deployed,
  all,
  python,
  ...
}:
let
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
  launcherWithFakes = pkgs.callPackage ../blender-gpu-defaults {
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

in
{
  # The HIP device choice of Cycles keeps the render settings, with a fake bpy.
  blender-cycles-gpu = python "blender-cycles-gpu" ./blender-cycles-gpu.py {
    args = [ ../blender-gpu-defaults/scripts/startup/cycles_hip_gpu.py ];
  };

  # The deployed Blender loads the startup script in a sandbox without a GPU and keeps a CPU scene on the CPU.
  blender-gpu-fallback = all "blender-gpu-fallback" (
    map (
      blender:
      pkgs.runCommand "blender-gpu-fallback" { } ''
        export HOME=$TMPDIR
        ${blender}/bin/blender -b --factory-startup --python-expr '
        import bpy
        scene = bpy.context.scene
        scene.render.engine = "CYCLES"
        scene.cycles.samples = 7
        bpy.ops.wm.save_as_mainfile(filepath="scene.blend")
        '
        ${blender}/bin/blender -b scene.blend --python-expr '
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
    ) (deployed (lib.hasPrefix "blender-gpu-defaults-"))
  );

  # The launcher's Vulkan default, the OpenGL choice, and the GameMode request and release, with a fake blender and gamemoded.
  blender-launcher = python "blender-launcher" ./blender-launcher.py { args = [ launcherWithFakes ]; };

  minecraft-setup-hooks = python "minecraft-setup-hooks" ./minecraft-setup-hooks.py {
    tools = [ pkgs.gawk ];
    args = [ ../minecraft-setup-hooks.sh ];
  };
}
