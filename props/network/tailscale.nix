# LAN の外からもマシン間 SSH とリモートビルドを通す経路。全ホストを tailnet に参加させ、MagicDNS 名
# （例 nixos-desktop）で到達させる。初回だけ各ホストで `sudo tailscale up` を実行してブラウザで認証する
# （docs/howtouse/tailscale.md）。
{
  public =
    { }:
    {
      interface = "tailscale0";
    };
}
