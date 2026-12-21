# 目的: Quaderno の受け渡しフォルダと PDF をやりとりする（docs/howtouse/quaderno.md）。
# Send フォルダに置いた PDF を送り、quaderno receive を実行したときに受け渡しフォルダの PDF を手元へ落とす。
{ config, host, ... }:
let
  _KEEP = "7d";
  _cache =
    { home }:
    home + "/.cache/quaderno";
  received = _cache { home = config.home.homeDirectory; } + "/Received";
in
{
  systemd.user.tmpfiles.rules = [
    ((("d " + received) + " 0700 - - ") + _KEEP)
    ((("L " + config.home.homeDirectory) + "/Quaderno/Received - - - - ") + received)
  ];
  local.quaderno = {
    exchange = {
      remote = host.quaderno_exchange_remote or "Document/PC-Exchange";
      send_dir = host.quaderno_send_dir or (config.home.homeDirectory + "/Quaderno/Send");
      receive_dir = _cache { home = config.home.homeDirectory; } + "/Received";
      receive_state = _cache { home = config.home.homeDirectory; } + "/received.json";
    };
  };
}
