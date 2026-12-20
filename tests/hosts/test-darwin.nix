{
  from = [ ../../props ];
  system = "aarch64-darwin";
  state_version = "25.11";
  users = {
    # tests/default.nix の架空のユーザーが使う。
    test = {
      purposes = [
        "home_base"
        "dev_tools"
        "shell"
        "git"
        "private_repos"
      ];
    };
  };
}
