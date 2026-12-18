# 利用目的: このホストの設定を管理する。/etc/nixos を管理するユーザーの checkout に向け、checkout を pull-repos（private_repos）で更新できるようにする。管理するユーザーが purposes で選ぶ。
{
  role = true;
  user_nixos =
    { checkout }:
    # /etc/nixos 自体を flake の参照にできるよう、flake.nix だけでなく checkout 全体を指す。
    {
      systemd.tmpfiles.rules = [ ("L+ /etc/nixos - - - - " + checkout.root) ];
    };
}
