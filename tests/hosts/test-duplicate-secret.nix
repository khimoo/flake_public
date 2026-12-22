{
  from = [
    ../../props
    ./test-duplicate-secret.dsl
  ];
  system = "x86_64-linux";
  state_version = "25.11";
  hostname = "test-duplicate-secret";
  modules = [
    {
      home-manager.users.test.local.personalFiles.secrets = [
        {
          secret = "a";
          path = ".config/x";
        }
        {
          secret = "b";
          path = ".config/x";
        }
      ];
    }
  ];
  users = {
    test = { };
  };
}
