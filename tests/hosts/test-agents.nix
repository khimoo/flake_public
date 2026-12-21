{
  from = [
    ../../props
    ./test-agents.dsl
  ];
  system = "x86_64-linux";
  state_version = "25.11";
  hostname = "test-agents";
  users = {
    test = { };
  };
}
