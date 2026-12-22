{ ... }:
{
  users.users.test-ssh-collision = {
    isNormalUser = true;
  };
  # The key name collides with the owner's LAN key: secrets stops this.
  home-manager.users.test-ssh-collision.local.personalFiles.sshKeys = [
    {
      secret = "git_ssh_key";
      name = "id_github";
    }
  ];
}