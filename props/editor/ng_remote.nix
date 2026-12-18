# `ng-remote`: 自分用サーバの作業場所（serve_workspace）を sshfs でマウントし、手元の ng で開く。
# fusermount3 は programs.fuse.enable が /run/wrappers/bin に置く setuid wrapper を使うため deps に入れない。
{ pkgs }:
{
  home =
    { ng, find_home_server }:
    if !(find_home_server.services ? serve_workspace) then
      builtins.throw "ng_remote: no server runs serve_workspace"
    else
      {
        home.packages = [
          (pkgs.writeShellApplication {
            name = "ng-remote";
            runtimeInputs = [
              ng.package
              pkgs.sshfs
              pkgs.openssh
              pkgs.util-linux
              pkgs.coreutils
            ];
            runtimeEnv = {
              NG_REMOTE_HOST = find_home_server.services.serve_workspace.tailnet;
              NG_REMOTE_LUA = pkgs.writeText "ng-remote.lua" (
                (builtins.readFile ../../modules/home-manager/dev/ng-remote/ng-remote.lua)
              );
            };
            text = builtins.readFile ../../modules/home-manager/dev/ng-remote/ng-remote.sh;
          })
        ];
      };
}
