{ ... }:
{
  users.users.test-ssh-duplicate = {
    isNormalUser = true;
  };
  # Two keys with the same filename: personal_files stops this.
  home-manager.users.test-ssh-duplicate.local.personalFiles.sshKeys = [
    {
      secret = "a";
      name = "id_test";
    }
    {
      secret = "b";
      name = "id_test";
    }
  ];
}