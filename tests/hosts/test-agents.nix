{
  from = [ ../../props ];
  system = "x86_64-linux";
  state_version = "25.11";
  timezone = "Asia/Tokyo";
  hostname = "test-agents";
  purposes = [ "codex_policy" ];
  users = {
    test = {
      purposes = [
        "github_git_protocol"
        "agent_config"
      ];
    };
  };
}
