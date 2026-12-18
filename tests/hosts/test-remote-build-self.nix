{ framework }:
framework.host {
  props = [ ../../props ];
  system = "x86_64-linux";
  state_version = "25.11";
  timezone = "Asia/Tokyo";
  hostname = "nixos-desktop";
  users = [
    {
      name = "test";
      purposes = [ "remote_build" ];
    }
  ];
}
