{
  from = [
    ../../props
    ./test-quaderno-other-home.dsl
  ];
  system = "x86_64-linux";
  state_version = "25.11";
  hostname = "test-quaderno-other-home";
  backup_dir = "/home/another-user";
  quaderno_archive = "quaderno";
  users = {
    test = { };
  };
}
