{
  from = [
    ../props
    ./unmanaged.dsl
  ];
  system = "x86_64-linux";
  state_version = "25.11";
  users.carol = {
    home_manager = false;
  };
}
