{ framework }:
framework.host {
  props = [ ../../props ];
  system = "x86_64-linux";
  state_version = "25.11";
  timezone = "Asia/Tokyo";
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
  users = [
    {
      name = "test";
      purposes = [ "personal_files" ];
    }
  ];
}
