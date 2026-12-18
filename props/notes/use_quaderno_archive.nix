# 手段: 自分用サーバの Quaderno のアーカイブを使う。Quaderno で書いた PDF を、ssh でアーカイブへ送って取り込む（クライアントの側。docs/howtouse/quaderno.md）。
{
  writes =
    {
      quaderno,
      host,
      find_home_server,
    }:
    if !(find_home_server.services ? serve_quaderno_archive) then
      builtins.throw "use_quaderno_archive: no server runs serve_quaderno_archive"
    else
      [
        {
          target = "quaderno";
          value = {
            pull = {
              ssh = find_home_server.services.serve_quaderno_archive.tailnet;
              remote_root = host.quaderno_remote_root or "Document";
            };
          };
        }
      ];
}
