# The GPU queue in the home of a user, on a machine with systemd and a fake GPU.
{ pkgs, inputs, ... }:
{
  # The Home Manager declarations reach the program, and its queue keeps its guarantees with real scopes.
  gpu-queue-next-home = pkgs.testers.runNixOSTest {
    name = "gpu-queue-next-home";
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
          "d /run/gpu"
          "f /run/gpu/mem_info_vram_total 0644 - - - ${toString (8000 * 1024 * 1024)}"
          "f /run/gpu/mem_info_vram_used 0644 - - - ${toString (5000 * 1024 * 1024)}"
        ];
        home-manager = {
          useGlobalPkgs = true;
          useUserPackages = true;
          users.alice = {
            imports = [ ../gpu_queue_next.home.nix ];
            home.stateVersion = "25.11";
            local.gpuQueue = {
              device = "/run/gpu";
              tasks = {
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
          };
        };
      };
    testScript = ''
      machine.wait_for_unit("user@1000.service")
      machine.wait_for_unit("home-manager-alice.service")
      alice = "su - alice -c 'export XDG_RUNTIME_DIR=/run/user/1000; {}'".format
      assert machine.succeed(alice("gpu-queue run fits called")) == "declared called\n"
      assert machine.execute(alice("gpu-queue try large"))[0] == 75
      machine.succeed(
          alice("GPU_QUEUE=$(command -v gpu-queue) python3 ${../../../projects/gpu-queue-next/tests/test_gpu_queue.py}"),
          timeout=300,
      )
    '';
  };
}
