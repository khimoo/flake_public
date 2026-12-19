{ framework }:
framework.host {
  props = [
    ../../props
    ../props
  ];
  machine = "machine_test";
  system = "x86_64-linux";
  state_version = "25.11";
  users = [
    {
      name = "test";
      purposes = [
        "codex_policy"
        "agent_config"
      ];
    }
  ];
}
