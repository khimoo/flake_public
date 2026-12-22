# 目的: Quaderno の文書を受け取るアーカイブと、取り込みの記録を持つ（サーバの側。docs/architecture/quaderno.md）。
# 記録をサーバの1か所に置くので、どのホストのクライアントが Quaderno を見つけても、同じ改訂を二度取り込まない。
backup_dir: quaderno_archive:
{
  config,
  lib,
  pkgs,
  ...
}:
let
  path = (import ../system/backup_storage.nix { inherit lib backup_dir; }).path quaderno_archive;
  # user は config から決まる引数なので、モジュールの形を user で変えず、値の側で確かめる。
  archive =
    if !lib.hasPrefix "/" path then
      throw "quaderno: archive must be an absolute path"
    else if lib.hasPrefix "/home/" path && !lib.hasPrefix "${config.home.homeDirectory}/" path then
      throw "quaderno: archive points to another user's home"
    else
      path;
in
{
  home.packages = [
    (pkgs.writeShellApplication {
      name = "quaderno-archive";
      runtimeInputs = [ pkgs.python3 ];
      runtimeEnv = {
        QUADERNO_ARCHIVE_DIR = archive;
        QUADERNO_STATE_FILE = "${config.home.homeDirectory}/.local/state/quaderno/state.json";
      };
      text = ''
        exec python3 ${./quaderno_archive.py} "$@"
      '';
    })
  ];
}
