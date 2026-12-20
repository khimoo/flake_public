{
  from = [ ../props ];
  system = "x86_64-linux";
  state_version = "25.11";
  users.carol = {
    purposes = [ "mine" ];
    home_manager = false;
  };
}
