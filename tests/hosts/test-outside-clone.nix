{
  from = [
    ../../props
    ./test-outside-clone.dsl
  ];
  system = "x86_64-linux";
  state_version = "25.11";
  hostname = "test-outside-clone";
  modules = [
    {
      home-manager.users.test.local.personalFiles.repos = [
        {
          url = "one";
          dest = "../another-user/repo";
        }
      ];
    }
  ];
  users = {
    test = { };
  };
}
