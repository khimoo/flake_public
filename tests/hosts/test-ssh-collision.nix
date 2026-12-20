{
  from = [ ../../props ];
  system = "x86_64-linux";
  state_version = "25.11";
  timezone = "Asia/Tokyo";
  hostname = "test-ssh-collision";
  purposes = [ "codex_policy" ];
  users = {
    test-ssh-collision = {
      purposes = [
        "personal_files"
        "agent_config"
      ];
      ssh_keys = [
        {
          secret = "git_ssh_key";
          name = "id_github";
        }
      ];
    };
  };
}
