# 手段: ほかのホストへ ssh で接続するための Host ブロックを書く。接続先は、ssh_server のあるホストで
# LAN の公開鍵を受け入れるアカウント（authorize_lan_key）。selections（各ホストの各ユーザーが選んだ規則）から求めるので、ホストのファイルには書かない。
{
  config,
  lib,
  selections,
  ...
}:
let
  ssh = import ./connect_ssh.nix { inherit lib selections; };
  short = lib.removePrefix "nixos-";
  block =
    {
      user,
      patterns,
      hostname,
    }:
    ''
      Host ${patterns}
        HostName ${hostname}
        User ${user}
        IdentityFile ~/${ssh.identity_file}
        StrictHostKeyChecking accept-new
        ConnectTimeout 10
    '';
in
{
  # tailnet 越しの接続名（<短い名前>-ts）も書くかどうか（connect_ssh_tailnet）。
  options.local.connect_ssh.tailnet = lib.mkOption {
    type = lib.types.bool;
    default = false;
  };
  config = {
    programs.ssh.extraConfig = lib.concatStrings (
      lib.mapAttrsToList (
        name: user:
        block {
          inherit user;
          patterns = "${short name} ${name} ${name}.local";
          hostname = "${name}.local";
        }
        + lib.optionalString config.local.connect_ssh.tailnet (block {
          inherit user;
          patterns = "${short name}-ts";
          hostname = name;
        })
      ) ssh.login
    );
  };
}
