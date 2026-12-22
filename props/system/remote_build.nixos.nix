# 手段: このホストの Nix のビルドを、自分用サーバ（serve_builds）に任せる（クライアントの側）。
# machine はこのホストの名前、server は自分用サーバの名前。local_builds は事実の値（false なら max-jobs を 0 に）。
machine: server: local_builds: { lib, ... }:
if machine == server then
  throw "remote_build: this host is the home server"
else
  {
    nix.distributedBuilds = true;
    nix.settings = {
      builders-use-substitutes = true;
    }
    // lib.optionalAttrs (!local_builds) { max-jobs = 0; };
  }
