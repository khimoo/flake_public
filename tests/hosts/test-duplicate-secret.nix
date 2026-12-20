{
  from = [ ../../props ];
  system = "x86_64-linux";
  state_version = "25.11";
  hostname = "test-duplicate-secret";
  secrets = [
    {
      secret = "a";
      path = ".config/x";
    }
    {
      secret = "b";
      path = ".config/x";
    }
  ];
  users = {
    test = {
      purposes = [ "personal_files" ];
    };
  };
}
