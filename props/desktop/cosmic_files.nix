# 道具: GUI のファイラー COSMIC Files。アプリ一覧に出し、フォルダーを開く既定のアプリ（xdg-open、ハブの Files）にする。
# ブラウザの「フォルダーを開く」は org.freedesktop.FileManager1 を探し、無ければ親フォルダーをこの既定のアプリで開く。
# FileManager1 を持つ cosmic-files-applet はデスクトップアイコンも描くので登録しない（開いたファイルは選択されない）。
{ pkgs }:
{
  writes =
    { gui_apps }:
    [
      {
        target = "gui_apps";
        kwargs = {
          pkg = pkgs.cosmic-files;
          desktop = "com.system76.CosmicFiles.desktop";
          mime = [ "inode/directory" ];
        };
      }
    ];
}
