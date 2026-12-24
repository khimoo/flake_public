# 手段: 常駐する Hermes の専用の鍵を、このアカウントで受け付ける（操作される側）。
# このアカウントでできることは全部できる。鍵を分けるのは、ほかの接続に触れずに Hermes だけを止められるようにするため。
name:
{ config, ... }:
{
  # 転送を禁じ、tailnet（Tailscale が割り当てる範囲）からの接続だけを受け付ける。
  users.users.${name}.openssh.authorizedKeys.keys = [
    ''from="100.64.0.0/10,fd7a:115c:a1e0::/48",restrict,pty ${config.local.owner.hermes_public_key}''
  ];
}
