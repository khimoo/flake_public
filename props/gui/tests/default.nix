{
  lib,
  pkgs,
  homes,
  all,
  python,
  ...
}:
let
  wrap = import ../gui_wrapper.nix { inherit lib pkgs; };
  profileCheck = import ../gui_profile_check.nix { inherit lib pkgs; };
  fails = pkgs.testers.testBuildFailure;

  fakeApp = pkgs.runCommand "fake-app" { } ''
    mkdir -p "$out/bin" "$out/share/applications"
    cat > "$out/bin/app" <<'EOF'
    #!${pkgs.runtimeShell}
    engine=/nix/store/fake/bin/electron
    echo "''${DRI_PRIME-unset} $*"
    EOF
    chmod +x "$out/bin/app"
    ln -s "$out/bin/app" "$out/bin/alias"
    printf '[Desktop Entry]\nType=Application\nName=App\nExec=%s/bin/app desktop\n' "$out" \
      > "$out/share/applications/app.desktop"
  '';
  wrapped =
    app:
    wrap {
      app = {
        pkg = fakeApp;
        bin = "app";
        wayland = false;
      }
      // app;
      guiGpu = {
        mainRenderNode = "/dev/dri/main";
        mainGpuId = "1:2";
        compositorRenderNode = "/dev/dri/compositor";
      };
    };
in
{
  gui-gpu-profile = all "gui-gpu-profile" (
    map (user: user.local.gui_gpu_profile_check) (
      builtins.filter (user: (user.local.gui_gpu or null) != null) homes
    )
  );
  gui-gpu-profile-bypass =
    pkgs.runCommand "gui-gpu-profile-bypass"
      {
        failed = fails (profileCheck {
          packages = [ fakeApp ];
          approved = [ ];
        });
      }
      ''
        grep -F "${fakeApp} installs app.desktop without local.gui_apps registration" "$failed/testBuildFailure.log"
        touch "$out"
      '';

  gui-gpu-wrapper =
    pkgs.runCommand "gui-gpu-wrapper"
      {
        undeclared = fails (wrapped {
          gpu = "main";
          chromium = false;
        });
      }
      ''
        export DRI_PRIME=session
        starts() {
          local app=$1 expected=$2
          diff <(echo "$expected arg") <("$app/bin/app" arg)
          diff <(echo "$expected arg") <("$app/bin/alias" arg)
          diff <(echo "$expected desktop") <($(sed -n 's/^Exec=//p' "$app/share/applications/app.desktop"))
        }
        starts ${
          wrapped {
            gpu = "main";
            chromium = true;
          }
        } "1:2! --render-node-override=/dev/dri/main"
        starts ${
          wrapped {
            gpu = "compositor";
            chromium = true;
          }
        } "unset --render-node-override=/dev/dri/compositor"
        grep -F "contains a Chromium/Electron launcher" "$undeclared/testBuildFailure.log"
        touch "$out"
      '';

  gui-gpu-audit = python "gui-gpu-audit" ./gpu-audit.py { env.GPU_AUDIT_SCRIPT = ../gpu-audit.py; };
}
