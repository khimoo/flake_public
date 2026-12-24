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
  register = import ./hermes_register_machine.nix {
    inherit pkgs;
    home = config.home.homeDirectory;
  };
in
{
  # hermes は起動時に ~/.hermes/skills を作るので、agent_links がそこにリンクを張る linkGeneration の後に動かす。
  home.activation.hermesMachine = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
    run ${lib.getExe register} ${ssh.short server} ${ssh.tailnet server} client \
      || warnEcho "Hermes の接続「${ssh.short server}」を登録できませんでした（docs/howtouse/cli-tools/hermes-agent.md）"
  '';
}
