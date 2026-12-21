# 自分用サーバで作業するホストで AI エージェントを使うとき、重い処理は自分用サーバで実行するよう、エージェントのシステム層に指示を書く。
# 接続先は、自分用サーバの作業場所（serve_workspace）。Claude Code は /etc/claude-code/CLAUDE.md、Codex は codex_policy の developer_instructions で読む。
server:
{ lib, ... }:
let
  ssh = import ../network/ssh.nix { inherit lib; };
  target = ssh.tailnet server;
  notes = "# このマシン\n\nこのマシンは、重い処理を自分用サーバ（`ssh ${target}`）に任せる。\n\n- メモリを多く使う処理と GPU が要る処理は、まず自分用サーバで実行できるか確かめ、できればそこで実行する。作業ツリーは自分用サーバの `/tmp` にコピーして使う。\n- 自分用サーバで実行できないときは、処理のピークメモリと CPU 負荷を概算し、`nproc` と `free -m` で確かめたこのマシンの空きと比べて、フリーズしないと判断できたときだけ手元で実行する。判断できなければ実行せず、人間に確認する。\n- Nix のビルドは自分用サーバに任せる。手元でビルドするときは、上の判断を経てから `--max-jobs` を渡す。\n";
in
{
  environment.etc."claude-code/CLAUDE.md".text = notes;
  local.codex_policy.notes.agent_offload_notes = [ notes ];
}
