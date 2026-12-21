{
  from = [
    ../../props
    ./test-xsaved-two-users.dsl
  ];
  system = "x86_64-linux";
  state_version = "25.11";
  hostname = "test-xsaved-two-users";
  users = {
    # Web UI の名前は tailnet に 1 つなので、1 台で xsaved を動かすのは 1 人まで（purposes の等式衝突で止める）。
    alice = { };
    bob = { };
  };
}
