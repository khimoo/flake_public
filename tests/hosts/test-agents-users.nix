{
  from = [
    ../../props
    ./test-agents-users.dsl
  ];
  system = "x86_64-linux";
  state_version = "25.11";
  hostname = "test-agents-users";
  users = {
    alice = { };
    carol = { };
    bob = { };
    unmanaged = {
      home_manager = false;
    };
  };
}
