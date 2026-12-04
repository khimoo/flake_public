# 道具: GUI のファイラー COSMIC Files。アプリ一覧に出し、フォルダーを開く既定のアプリ（xdg-open、ハブの Files）にする。
# ブラウザの「フォルダーを開く」は org.freedesktop.FileManager1 を探し、無ければ親フォルダーをこの既定のアプリで開く。
# FileManager1 を持つ cosmic-files-applet はデスクトップアイコンも描くので登録しない（開いたファイルは選択されない）。
def writes(gui_apps):
    return [write(gui_apps, pkg = pkg("cosmic-files"), desktop = "com.system76.CosmicFiles.desktop", mime = ["inode/directory"])]
