# 手段: GitHub への ssh に GitHub 用の鍵（~/.ssh/id_github）を使う。鍵を置くコンポーネントが requires に挙げる。
{
  nixos =
    { }:
    {
      programs.ssh.extraConfig = ''
        Host github.com
          User git
          IdentityFile ~/.ssh/id_github
      '';
    };
}
