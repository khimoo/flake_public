# 手段: git のコミットに、持ち主の名前とメール（持ち主の値 git_username と git_email）を使う。
{ config, ... }:
{
  programs.git.settings.user = {
    name = config.local.owner.git_username;
    email = config.local.owner.git_email;
  };
}
