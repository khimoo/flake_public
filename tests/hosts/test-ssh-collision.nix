{
  from = [
    ../../props
    ./test-ssh-collision.dsl
  ];
  system = "x86_64-linux";
  state_version = "25.11";
  hostname = "test-ssh-collision";
  users = {
    test-ssh-collision = {
      ssh_keys = [
        {
          secret = "git_ssh_key";
          name = "id_github";
        }
      ];
    };
  };
}
