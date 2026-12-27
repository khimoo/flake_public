# GPU Queue のタスク（plamo.nix の gpu_task）のコマンド。呼び出し元（projects/plamo-translate）が標準入力を閉じるまで server を動かす。
{
  lib,
  writeShellApplication,
  coreutils,
  systemd,
  util-linux,
  server,
}:
writeShellApplication {
  name = "plamo-8b";
  runtimeInputs = [
    coreutils
    systemd
    util-linux
  ];
  text = ''
    # 残ったプロセスは順番を持ち続ける。このシェルが SIGKILL で消えたときは、カーネルが子を止める。
    exec 3<&0
    setpriv --pdeathsig KILL systemd-cat --identifier=plamo-8b ${lib.escapeShellArg server} </dev/null &
    server=$!
    setpriv --pdeathsig KILL cat <&3 >/dev/null &
    reader=$!
    trap 'kill -KILL "$server" "$reader" 2>/dev/null; wait' EXIT
    trap 'exit 143' TERM
    echo started
    # 読み込みに失敗したサーバも、すぐに順番を返す。
    wait -n || true
  '';
}
