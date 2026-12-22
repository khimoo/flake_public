{ ... }:
{
  users.users.test = {
    isNormalUser = true;
  };
  # A secret destination above the home: personal_files stops this.
  home-manager.users.test.local.personalFiles.secrets = [
    {
      secret = "a";
      path = "/home/another-user/x";
    }
  ];
}