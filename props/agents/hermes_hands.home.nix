# 手段: 常駐する Hermes に、ほかのホストでコマンドを実行しファイルを編集することを許す（Hermes の側）。
target:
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
  home.activation."hermesHands-${target}" = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
    run ${lib.getExe register} ${ssh.short target} ${ssh.tailnet target} hands \
      || warnEcho "Hermes が操作するホスト「${ssh.short target}」を登録できませんでした（docs/howtouse/cli-tools/hermes-agent.md）"
  '';
}
