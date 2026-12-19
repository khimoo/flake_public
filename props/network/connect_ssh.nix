# 手段: ほかのホストへ ssh で接続するための Host ブロックを書く。接続先は、ssh_server のあるホストで
# LAN の公開鍵を受け入れるアカウント（authorize_lan_key）。selections（各ホストの各ユーザーが選んだ規則）から求めるので、ホストのファイルには書かない。
# 鍵のファイル名。置くのは lan_ssh_key で、この名前を公開値から読む。
{ lib, selections }:
let
  identityFile = ".ssh/id_lan";
  short = lib.removePrefix "nixos-";
  # ホストごとのログイン名。sshd を動かすホストで authorize_lan_key を選んだアカウント。
  loginsOf =
    selections:
    lib.filterAttrs (_: login: login != null) (
      builtins.mapAttrs (
        host: users:
        let
          owners = builtins.attrNames (lib.filterAttrs (_: lib.elem "authorize_lan_key") users);
        in
        if !lib.any (lib.elem "ssh_server") (builtins.attrValues users) then
          null
        else if builtins.length owners > 1 then
          throw "connect_ssh: host ${host} has more than one user with authorize_lan_key: ${builtins.concatStringsSep ", " owners}"
        else if owners != [ ] then
          builtins.head owners
        else
          null
      ) selections
    );
  logins = loginsOf selections;
in
# LAN（Host <短い名前>）と tailnet 越し（Host <短い名前>-ts）の接続名。
{
  identity_file = identityFile;
  login = logins;
  lan = builtins.mapAttrs (name: _: short name) logins;
  tailnet = builtins.mapAttrs (name: _: "${short name}-ts") logins;
}
