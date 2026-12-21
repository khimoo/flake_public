# 手段: このホストの Nix のビルドを、自分用サーバ（serve_builds）に任せる（クライアントの側）。
server:
{ lib, host, ... }:
if server == host.hostname then
  throw "remote_build: this host is the home server"
else
  {
    nix.distributedBuilds = true;
    nix.settings = {
      builders-use-substitutes = true;
    }
    // lib.optionalAttrs (!(host.local_builds or true)) { max-jobs = 0; };
  }
