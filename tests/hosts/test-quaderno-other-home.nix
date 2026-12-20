{
  from = [ ../../props ];
  system = "x86_64-linux";
  state_version = "25.11";
  timezone = "Asia/Tokyo";
  hostname = "test-quaderno-other-home";
  backup_dir = "/home/another-user";
  quaderno_archive = "quaderno";
  purposes = [ "ssh_server" ];
  users = {
    test = {
      purposes = [ "serve_quaderno_archive" ];
    };
  };
}
