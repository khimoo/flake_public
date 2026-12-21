{
  from = [
    ../../props
    ./test-remote-build-self.dsl
  ];
  system = "x86_64-linux";
  state_version = "25.11";
  hostname = "test-remote-build-self";
  users = {
    test = { };
  };
}
