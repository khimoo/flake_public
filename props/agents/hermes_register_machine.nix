# 手段: Hermes の接続の一覧に 1 件を登録する（use_hermes と hermes_hands が switch のときに呼ぶ）。
# 一覧（~/.hermes/gateway-connections.json）には Hermes とアプリも書き込むので、store へのリンクにしない。
{ pkgs, home }:
pkgs.writeShellApplication {
  name = "hermes-register-machine";
  runtimeInputs = [
    pkgs.hermes-agent
    pkgs.jq
  ];
  runtimeEnv = {
    HERMES_HOME = home + "/.hermes";
    HERMES_PYTHON = "${pkgs.hermes-agent.hermesVenv}/bin/python";
  };
  text = builtins.readFile ./hermes-register-machine.sh;
}
