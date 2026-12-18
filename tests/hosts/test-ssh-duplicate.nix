{ framework }:
framework.host {
  props = [ ../../props ];
  system = "x86_64-linux";
  state_version = "25.11";
  timezone = "Asia/Tokyo";
  hostname = "test-ssh-duplicate";
  users = [
    {
      name = "test-ssh-duplicate";
      purposes = [ "personal_files" ];
      ssh_keys = [
        {
          secret = "a";
          name = "id_test";
        }
        {
          secret = "b";
          name = "id_test";
        }
      ];
    }
  ];
}
