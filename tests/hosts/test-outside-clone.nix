{
  from = [ ../../props ];
  system = "x86_64-linux";
  state_version = "25.11";
  timezone = "Asia/Tokyo";
  hostname = "test-outside-clone";
  private_repos = [
    {
      url = "one";
      dest = "../another-user/repo";
    }
  ];
  users = {
    test = {
      purposes = [ "personal_files" ];
    };
  };
}
