# 手段: ONLYOFFICE Desktop Editors で Office 文書を閲覧・編集する。
{ pkgs }:
{
  needs = [ "x86_64_linux" ];
  writes =
    { gui_apps }:
    [
      {
        target = "gui_apps";
        kwargs = {
          pkg = pkgs.onlyoffice-desktopeditors;
          desktop = "onlyoffice-desktopeditors.desktop";
          mime = [
            "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
            "application/vnd.ms-excel"
            "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
            "application/msword"
            "application/vnd.openxmlformats-officedocument.presentationml.presentation"
            "application/vnd.ms-powerpoint"
          ];
        };
      }
    ];
}
