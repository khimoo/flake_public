# 手段: 自分用サーバへ ssh で接続する。サービス（serve_*）ごとに、それを提供するホストとアカウントを roles から求め、鍵（lan_ssh_key）を置く。
# クライアントのコンポーネントは、このコンポーネントだけを requires に挙げる。
# サービスを公開するのは expose_services が有効なアカウント。
# クライアントは services の tailnet の接続名（desktop-ts、gce-ts など）で ssh する。この名前を解決できるのは
# connect_ssh_tailnet が書く Host ブロックだけなので、tailscale だけでは足りない。
{ lib }:
{
  public =
    { roles, connect_ssh }:
    let
      # roles.hosts.<host>.<user> は、そのユーザーで有効な役目のコンポーネント。
      offers = lib.concatLists (
        lib.mapAttrsToList (
          host: users:
          lib.concatLists (
            lib.mapAttrsToList (
              account: names:
              lib.optionals (lib.elem "expose_services" names) (
                map (name: { inherit name host account; }) (builtins.filter (lib.hasPrefix "serve_") names)
              )
            ) users
          )
        ) roles.hosts
      );
      byService = lib.groupBy (offer: offer.name) offers;
      shared = lib.findFirst (os: builtins.length os > 1) null (builtins.attrValues byService);
      at = offer: "${offer.host}/${offer.account}";
      servers = lib.filterAttrs (
        _: users: lib.any (lib.elem "expose_services") (builtins.attrValues users)
      ) roles.hosts;
    in
    if servers == { } then
      throw "find_home_server: no host has a user with expose_services"
    else if shared != null then
      throw "find_home_server: more than one server runs ${(builtins.head shared).name} (${at (builtins.elemAt shared 0)} and ${at (builtins.elemAt shared 1)})"
    else
      {
        # services.<serve_* のコンポーネント名> は、サービスを動かすホスト、アカウント、ssh に渡す接続先（LAN と tailnet 越し）。
        services = builtins.mapAttrs (
          _: os:
          let
            offer = builtins.head os;
          in
          {
            inherit (offer) host account;
            lan = connect_ssh.lan.${offer.host};
            tailnet = connect_ssh.tailnet.${offer.host};
          }
        ) byService;
      };
}
