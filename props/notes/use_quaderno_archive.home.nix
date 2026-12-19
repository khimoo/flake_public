# 手段: 自分用サーバの Quaderno のアーカイブを使う。Quaderno で書いた PDF を、ssh でアーカイブへ送って取り込む（クライアントの側。docs/howtouse/quaderno.md）。
{
  lib,
  host,
  selections,
  ...
}:
let
  find_home_server = import ../network/find_home_server.nix { inherit lib selections; };
in
if !(find_home_server.services ? serve_quaderno_archive) then
  throw "use_quaderno_archive: no server runs serve_quaderno_archive"
else
  {
    local.quaderno.pull = {
      ssh = find_home_server.services.serve_quaderno_archive.tailnet;
      remote_root = host.quaderno_remote_root or "Document";
    };
  }
