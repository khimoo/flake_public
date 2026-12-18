{ framework }:
framework.host {
  props = [ ../../props ];
  system = "x86_64-linux";
  state_version = "25.11";
  timezone = "Asia/Tokyo";
  hostname = "test-outside-secret";
  secrets = [
    {
      secret = "a";
      path = "/home/another-user/x";
    }
  ];
  users = [
    {
      name = "test";
      purposes = [ "personal_files" ];
    }
  ];
}
