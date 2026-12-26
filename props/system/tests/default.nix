# The GPU queue in the home of a user, on a machine with systemd and a fake GPU.
{
  pkgs,
  inputs,
  python,
  ...
}:
{
  gpu-queue-stop-caller = python "gpu-queue-stop-caller" ./gpu_queue_stop_caller.py {
    repo = [ ../gpu_queue_stop_caller.py ];
  };

  # The Home Manager declarations reach the program, and its queue keeps its guarantees with real scopes.
  gpu-queue-home = pkgs.testers.runNixOSTest {
    name = "gpu-queue-home";
    nodes.machine =
      { lib, pkgs, ... }:
      {
        imports = [ inputs.home-manager.nixosModules.home-manager ];
        environment.systemPackages = [ pkgs.python3 ];
        users.users.alice = {
          isNormalUser = true;
          uid = 1000;
          linger = true;
        };
        systemd.tmpfiles.rules = [
          "d /run/gpu 0755 alice"
          "f /run/gpu/mem_info_vram_total 0644 - - - ${toString (8000 * 1024 * 1024)}"
          "f /run/gpu/mem_info_vram_used 0644 - - - ${toString (5000 * 1024 * 1024)}"
        ];
        home-manager = {
          useGlobalPkgs = true;
          useUserPackages = true;
          users.alice = {
            imports = [ ../gpu_queue.home.nix ];
            home.stateVersion = "25.11";
            local.gpuQueue = {
              device = "/run/gpu";
              guard = [ (lib.getExe (pkgs.writeShellScriptBin "guard" "[ ! -e /run/gpu/busy ] && exec \"$@\"")) ];
              tasks = {
                sh = {
                  command = [
                    (lib.getExe pkgs.bash)
                    "-c"
                  ];
                  requiredVramMiB = 0;
                };
                fits = {
                  command = [
                    (lib.getExe' pkgs.coreutils "echo")
                    "declared"
                  ];
                  requiredVramMiB = [
                    (lib.getExe' pkgs.coreutils "echo")
                    "3000"
                  ];
                  provider = "server";
                };
                large = {
                  command = [ (lib.getExe' pkgs.coreutils "true") ];
                  requiredVramMiB = 3001;
                };
              };
              providers.server.release = [ (lib.getExe' pkgs.coreutils "true") ];
            };
            systemd.user.services.caller.Service = {
              Type = "exec";
              Environment = "GPU_QUEUE_CALLER=%n";
              # The signal of a stop reaches the main process, but not its children in the scope of a call.
              ExecStart = pkgs.writeShellScript "caller" ''
                while true; do
                  /etc/profiles/per-user/alice/bin/gpu-queue run sh "sleep infinity"
                done
              '';
              ExecStopPost = "${lib.getExe pkgs.python3} ${../gpu_queue_stop_caller.py}";
            };
          };
        };
      };
    testScript = ''
      machine.wait_for_unit("user@1000.service")
      machine.wait_for_unit("home-manager-alice.service")
      alice = "su - alice -c 'export XDG_RUNTIME_DIR=/run/user/1000; {}'".format
      assert machine.succeed(alice("gpu-queue run fits called")) == "declared called\n"
      assert machine.execute(alice("gpu-queue try large"))[0] == 75
      # At the first boot, the user manager can start before Home Manager has linked the units.
      machine.succeed(alice("systemctl --user daemon-reload; python3 ${./gpu_queue_calls.py}"), timeout=60)
      machine.succeed(
          alice("GPU_QUEUE=$(command -v gpu-queue) python3 ${../../../projects/gpu-queue/tests/test_gpu_queue.py}"),
          timeout=300,
      )
    '';
  };
}
