{ ... }:
{
  users.users.test = {
    isNormalUser = true;
  };
  # Two secrets at the same destination: personal_files stops this.
  home-manager.users.test.local.personalFiles.secrets = [
    {
      secret = "a";
      path = ".config/x";
    }
    {
      secret = "b";
      path = ".config/x";
    }
  ];
}