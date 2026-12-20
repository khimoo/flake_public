# 手段: 自分用サーバへ ssh で接続する。サービス（serve_*）ごとに、それを提供するホストとアカウントを selections から求め、鍵（lan_ssh_key）を置く。
# クライアントのコンポーネントは、規則の右辺に find_home_server だけを挙げる。
# サービスを提供するのは expose_services が有効なアカウント。サーバのサービス（xsaved の定期実行など）は systemd のユーザーのユニットなので、
# expose_services は linger を有効にし、ログインしていなくても動かす。
# クライアントは services の tailnet の接続名（desktop-ts、gce-ts など）で ssh する。この名前を解決できるのは
# connect_ssh_tailnet が書く Host ブロックだけなので、tailscale だけでは足りない。
{ lib, selections }:
let
  connect_ssh = import ./connect_ssh.nix { inherit lib selections; };
  # selections.<host>.users.<user> は、そのユーザーの plan が選んだ規則の名前。
  offers = lib.concatLists (
    lib.mapAttrsToList (
      host: plan:
      lib.concatLists (
        lib.mapAttrsToList (
          account: names:
          lib.optionals (lib.elem "expose_services" names) (
            map (name: { inherit name host account; }) (builtins.filter (lib.hasPrefix "serve_") names)
          )
        ) plan.users
      )
    ) selections
  );
  byService = lib.groupBy (offer: offer.name) offers;
  shared = lib.findFirst (os: builtins.length os > 1) null (builtins.attrValues byService);
  at = offer: "${offer.host}/${offer.account}";
  servers = lib.filterAttrs (
    _: plan: lib.any (lib.elem "expose_services") (builtins.attrValues plan.users)
  ) selections;
in
if servers == { } then
  throw "find_home_server: no host has a user with expose_services"
else if shared != null then
  throw "find_home_server: more than one server runs ${(builtins.head shared).name} (${at (builtins.elemAt shared 0)} and ${at (builtins.elemAt shared 1)})"
else
  {
    # services.<serve_* の規則名> は、サービスを動かすホスト、アカウント、ssh に渡す接続先（LAN と tailnet 越し）。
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
  }
