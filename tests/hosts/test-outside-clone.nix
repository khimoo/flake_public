{ ... }:
{
  users.users.test = {
    isNormalUser = true;
  };
  # A clone destination above the home: personal_files stops this.
  home-manager.users.test.local.personalFiles.repos = [
    {
      url = "one";
      dest = "../another-user/repo";
    }
  ];
}