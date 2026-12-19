{ framework }:
framework.host {
  props = [
    ../../props
    ../props
  ];
  machine = "machine_test";
  system = "x86_64-linux";
  users = [
    {
      name = "test-ssh-collision";
      purposes = [
        "codex_policy"
        "personal_files"
        "agent_config"
      ];
      ssh_keys = [
        {
          secret = "git_ssh_key";
          name = "id_github";
        }
      ];
    }
  ];
}
