{ ... }:
{
  users.users.test = {
    isNormalUser = true;
  };
  # Two clones of the same destination: private_repos stops this.
  home-manager.users.test.local.personalFiles.repos = [
    {
      url = "one";
      dest = "repo";
    }
    {
      url = "two";
      dest = "repo";
    }
  ];
}