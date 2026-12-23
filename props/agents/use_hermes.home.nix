# 手段: 自分用サーバの Hermes を、手元の Hermes Desktop から ssh で開く（クライアントの側。docs/howtouse/cli-tools/hermes-agent.md）。
server:
{
  config,
  lib,
  pkgs,
  ...
}:
let
  ssh = import ../network/ssh.nix { inherit lib; };
  register = pkgs.writeShellApplication {
    name = "hermes-register-machine";
    runtimeInputs = [
      pkgs.hermes-agent
      pkgs.jq
    ];
    runtimeEnv.HERMES_HOME = config.home.homeDirectory + "/.hermes";
    text = builtins.readFile ./hermes-register-machine.sh;
  };
in
{
  # 接続の一覧（~/.hermes/gateway-connections.json）には Hermes とアプリも書き込むので、store へのリンクにしない。
  # hermes は起動時に ~/.hermes/skills を作るので、agent_links がそこにリンクを張る linkGeneration の後に動かす。
  home.activation.hermesMachine = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
    run ${lib.getExe register} ${ssh.short server} ${ssh.tailnet server} \
      || warnEcho "Hermes の接続「${ssh.short server}」を登録できませんでした（docs/howtouse/cli-tools/hermes-agent.md）"
  '';
}
