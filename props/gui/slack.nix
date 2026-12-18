# 手段: Slack で連絡する。
{
  home =
    { }:
    # 起動はオーバーレイに任せ、ブラウザ認証の URL スキームだけ既定を指定する。
    {
      xdg.mimeApps.defaultApplications = {
        "x-scheme-handler/slack" = "slack.desktop";
      };
    };
}
