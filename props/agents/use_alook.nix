# 手段: 自分用サーバの Alook を使う。ssh でポートを転送して Web UI を開く（クライアントの側。docs/howtouse/cli-tools/alook.md）。
{ pkgs }:
{
  home =
    { find_home_server }:
    if !(find_home_server.services ? serve_alook) then
      builtins.throw "use_alook: no server runs serve_alook"
    else
      let
        service = find_home_server.services.serve_alook;
        remotes = (("home=" + service.lan) + " home-ts=") + service.tailnet;
      in
      {
        home.packages = [
          (pkgs.writeShellApplication {
            name = "alook-open";
            runtimeInputs = [
              pkgs.openssh
              pkgs.iproute2
              pkgs.coreutils
              pkgs.util-linux
              pkgs.xdg-utils
            ];
            runtimeEnv = {
              ALOOK_OPEN_REMOTES = remotes;
            };
            text = builtins.readFile ../../modules/home-manager/dev/alook-open.sh;
          })
        ];
      };
}
