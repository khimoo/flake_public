# 手段: このホストの Nix のビルドを、自分用サーバ（serve_builds）に任せる（クライアントの側）。
# 同時に何ジョブ送るか。上限は任せる先のホストが自分の max-jobs でかけるので、ここでは多めに送る。
{
  lib,
  host,
  selections,
  ...
}:
let
  builderOf =
    find_home_server:
    find_home_server.services.serve_builds or (throw "remote_build: no server runs serve_builds");
  find_home_server = import ../network/find_home_server.nix { inherit lib selections; };
in
if (builderOf find_home_server).host == host.hostname then
  throw "remote_build: this host is the home server"
else
  {
    nix.distributedBuilds = true;
    nix.settings = {
      builders-use-substitutes = true;
    }
    // lib.optionalAttrs (!(host.local_builds or true)) { max-jobs = 0; };
  }
