{ user }:
{
  github_secret = {
    secret = "git_ssh_key";
    path = user.home + "/.ssh/id_github";
    mode = "600";
  };
}
