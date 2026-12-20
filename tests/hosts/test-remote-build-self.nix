{
  from = [ ../../props ];
  system = "x86_64-linux";
  state_version = "25.11";
  hostname = "nixos-desktop";
  users = {
    test = {
      purposes = [ "remote_build" ];
    };
  };
}
