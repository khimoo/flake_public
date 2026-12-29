{
  config,
  pkgs,
  ...
}:
let
  checkout = import ../editor/checkout.nix { home = config.home.homeDirectory; };
in
{
  local.gui_apps.inkscape = [
    {
      pkg = pkgs.inkscape;
      gpu = "main";
    }
  ];
  # 新規文書の既定テンプレート。checkout への symlink なので、GUI の「デフォルトテンプレートとして
  # 設定」がリポジトリのファイルを直接書き換える。表示倍率やウィンドウ寸法も書き込まれるので、
  # commit 前に差分を確かめる（docs/howtouse/inkscape.md）。
  xdg.configFile."inkscape/templates/default.svg".source = config.lib.file.mkOutOfStoreSymlink (
    checkout.root + "/props/media/inkscape/default.svg"
  );
}
