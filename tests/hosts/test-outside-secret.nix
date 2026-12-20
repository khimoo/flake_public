{
  from = [ ../../props ];
  system = "x86_64-linux";
  state_version = "25.11";
  hostname = "test-outside-secret";
  secrets = [
    {
      secret = "a";
      path = "/home/another-user/x";
    }
  ];
  users = {
    test = {
      purposes = [ "personal_files" ];
    };
  };
}
