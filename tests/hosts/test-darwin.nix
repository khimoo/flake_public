{
  from = [
    ../../props
    ./test-darwin.dsl
  ];
  system = "aarch64-darwin";
  state_version = "25.11";
  users = {
    # tests/default.nix の架空のユーザーが使う。
    test = { };
  };
}
