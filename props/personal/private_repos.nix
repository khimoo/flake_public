{ home }:
{
  github_secret = {
    secret = "git_ssh_key";
    path = "${home}/.ssh/id_github";
    mode = "600";
  };
}
