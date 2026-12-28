# 手段: 設定 repo を読むだけの deploy key を、専用の接続名に結び付ける。
# github.com 全体に使うと、ほかの repo への接続までこの鍵で認証されて失敗する（docs/architecture/wsl.md）。
{ ... }:
{
  # timer は初めての接続で鍵を確かめられない。値は https://api.github.com/meta の ssh_keys。
  programs.ssh.knownHosts."github.com".publicKey =
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl";
  programs.ssh.extraConfig = ''
    Host github-agents-private
      HostName github.com
      User git
      IdentityFile ~/.ssh/id_agents_private
      IdentitiesOnly yes
  '';
}
