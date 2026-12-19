# 目的: Quaderno の受け渡しフォルダと PDF をやりとりする（docs/howtouse/quaderno.md）。
# Send フォルダに置いた PDF を送り、quaderno receive を実行したときに受け渡しフォルダの PDF を手元へ落とす。
{ host, user, ... }:
let
  _KEEP = "7d";
  _cache =
    { user }:
    user.home + "/.cache/quaderno";
  received = _cache { user = user; } + "/Received";
in
{
  systemd.user.tmpfiles.rules = [
    ((("d " + received) + " 0700 - - ") + _KEEP)
    ((("L " + user.home) + "/Quaderno/Received - - - - ") + received)
  ];
  local.quaderno = {
    exchange = {
      remote = host.quaderno_exchange_remote or "Document/PC-Exchange";
      send_dir = host.quaderno_send_dir or (user.home + "/Quaderno/Send");
      receive_dir = _cache { user = user; } + "/Received";
      receive_state = _cache { user = user; } + "/received.json";
    };
  };
}
