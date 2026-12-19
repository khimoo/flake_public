{ framework }:
framework.host {
  props = [
    ../../props
    ../props
  ];
  machine = "machine_test";
  system = "x86_64-linux";
  state_version = "25.11";
  timezone = "Asia/Tokyo";
  hostname = "test-agents-users";
  users = [
    {
      name = "alice";
      purposes = [
        "machine_base"
        "lan_ssh_key"
        "codex_policy"
        "git_identity"
        "agent_config"
        "etc_nixos_link"
      ];
    }
    {
      name = "carol";
      # T3 を選んだユーザーにだけ pstack-t3 のカタログが入ることを、同じホストの alice と比べて確かめる。
      purposes = [
        "machine_base"
        "lan_ssh_key"
        "codex_policy"
        "git_identity"
        "agent_config"
        "t3code"
      ];
    }
    {
      name = "bob";
      # clone する repo を持たないユーザーでも、pull-repos が flake の checkout を更新できることを確かめる。
      purposes = [
        "machine_base"
        "codex_policy"
        "git"
        "private_repos"
      ];
    }
    {
      name = "unmanaged";
      purposes = [ ];
      home_manager = false;
    }
  ];
}
