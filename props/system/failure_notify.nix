{ lib, pkgs }:
{
  public =
    { }:
    {
      on_failure = [ "notify-failure@%n.service" ];
    };
  home =
    { }:
    let
      notify = pkgs.writeShellScript "notify-failure" (
        lib.concatStrings [
          ''
            unit=$1
            # 同じユニットが失敗を繰り返しても通知が積み重ならないよう、前回の通知を置き換える。
            # 閉じた通知の ID を渡したときは、新しい通知になる。
            ids="$XDG_RUNTIME_DIR/notify-failure"
            mkdir -p "$ids"
            id=$(cat "$ids/$unit" 2>/dev/null) || id=0
            id=$(''
          (lib.getExe' pkgs.libnotify "notify-send")
          " --urgency=critical --app-name=systemd --print-id --replace-id=\"$id\" \\\n  \"$unit が失敗しました\" \"journalctl --user -u $unit で原因を確かめる\") &&\n  printf '%s\\n' \"$id\" > \"$ids/$unit\"\n"
        ]
      );
    in
    {
      systemd.user.services."notify-failure@" = {
        Unit = {
          Description = "%i の失敗をデスクトップに通知する";
        };
        Service = {
          Type = "oneshot";
          ExecStart = "${notify} %i";
        };
      };
    };
}
