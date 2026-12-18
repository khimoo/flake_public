# `cargo remote-run`: 自分用サーバの作業場所（serve_workspace）で build し、手元で実行する。
# cargo は devShell のものを、nix はシステムのものを使うので入れない。
{ pkgs }:
{
  home =
    { find_home_server }:
    if !(find_home_server.services ? serve_workspace) then
      builtins.throw "cargo_remote_run: no server runs serve_workspace"
    else
      {
        home.packages = [
          (pkgs.writeShellApplication {
            name = "cargo-remote-run";
            runtimeInputs = [
              pkgs.openssh
              pkgs.rsync
              pkgs.coreutils
              pkgs.gnugrep
            ];
            runtimeEnv = {
              CARGO_REMOTE_RUN_HOST = find_home_server.services.serve_workspace.tailnet;
            };
            text = builtins.readFile ../../modules/home-manager/dev/cargo-remote-run.sh;
          })
        ];
      };
}
