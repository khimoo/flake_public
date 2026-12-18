{ framework }:
framework.host {
  props = [ ../../props ];
  system = "x86_64-linux";
  state_version = "25.11";
  users = [
    {
      name = "test";
      purposes = [
        "codex_policy"
        "agent_config"
        "nixos_system"
        "linux"
      ];
    }
  ];
}
