{ framework }:
framework.host {
  props = [ ../../props ];
  system = "x86_64-linux";
  state_version = "25.11";
  timezone = "Asia/Tokyo";
  hostname = "test-duplicate-clone";
  private_repos = [
    {
      url = "one";
      dest = "repo";
    }
    {
      url = "two";
      dest = "repo";
    }
  ];
  users = [
    {
      name = "test";
      purposes = [ "personal_files" ];
    }
  ];
}
