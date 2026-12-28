# 手段: 常駐する Hermes の Claude Code に、ほかの PC の専用ブラウザを操作させる（Hermes の側）。
target:
{ lib, pkgs, ... }:
let
  browser = import ./hermes_browser.nix { };
  ssh = import ../network/ssh.nix { inherit lib; };
  address = "127.0.0.1:${toString browser.port}";
in
{
  # プロバイダー（hermes-claude-cli）は、このコマンドがあるときだけブラウザを渡す。
  home.packages = [
    (pkgs.writeShellScriptBin "hermes-browser-mcp" ''
      # Hermes はチャットの中だと実行の前に人に聞くが、Claude Code に貸したこのツールの質問はチャットに出ず、必ず断られる。
      # 代わりに Claude Code の auto モードが 1 回ごとに確かめる。
      unset HERMES_EXEC_ASK HERMES_GATEWAY_SESSION HERMES_SESSION_PLATFORM
      export BROWSER_CDP_URL=http://${address}
      exec ${pkgs.hermes-agent.hermesVenv}/bin/python ${./hermes-browser-mcp.py}
    '')
  ];

  systemd.user.sockets.hermes-browser = {
    Unit.Description = "Hermes が操作するブラウザへの入口";
    Socket = {
      ListenStream = address;
      Accept = true;
    };
    Install.WantedBy = [ "sockets.target" ];
  };
  systemd.user.services."hermes-browser@" = {
    Unit.Description = "${target} のブラウザへの接続";
    Service = {
      # PC が眠っていれば失敗する。それはサーバの異常ではないので、失敗したユニットとして残さない。
      ExecStart = "-${lib.getExe pkgs.openssh} -T -o BatchMode=yes ${ssh.tailnet target} ${browser.connect}";
      StandardInput = "socket";
      StandardOutput = "socket";
      StandardError = "journal";
    };
  };
}
