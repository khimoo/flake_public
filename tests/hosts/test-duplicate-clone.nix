{
  from = [
    ../../props
    ./test-duplicate-clone.dsl
  ];
  system = "x86_64-linux";
  state_version = "25.11";
  hostname = "test-duplicate-clone";
  modules = [
    {
      home-manager.users.test.local.personalFiles.repos = [
        {
          url = "one";
          dest = "repo";
        }
        {
          url = "two";
          dest = "repo";
        }
      ];
    }
  ];
  users = {
    test = { };
  };
}
