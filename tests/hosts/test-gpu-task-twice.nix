{ ... }:
let
  task = argument: {
    local.gpuQueue.tasks.same = {
      command = [
        "/bin/task"
        argument
      ];
      requiredVramMiB = 1;
    };
  };
in
{
  users.users.test = {
    isNormalUser = true;
  };
  # Two modules declare one task. Merged, the command would hold the arguments of both.
  home-manager.users.test = {
    imports = [
      (task "one")
      (task "two")
    ];
    local.gpuQueue.device = "/sys/gpu";
  };
}
