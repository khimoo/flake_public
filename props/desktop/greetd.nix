# 目的: ログイン画面。greetd の上で tuigreet（文字だけの画面）を出し、ログインしたら Niri のセッションに入る。
{ pkgs }:
{
  needs = [ "nixos_system" ];
  # 起動時のメッセージが tuigreet の画面に割り込まないようにする。
  nixos =
    { xkb }:
    {
      # セッションは Niri だけなので、選択画面を出さずに niri-session を起動する。
      # --remember は最後にログインしたユーザー名を /var/cache/tuigreet に残す。
      services.greetd.settings.default_session.command =
        "${pkgs.tuigreet}/bin/tuigreet --time --remember --asterisks --cmd niri-session";
      # ログイン画面（仮想コンソール）のキー配列を Niri と同じ XKB の配列にする。
      services.xserver.xkb.layout = xkb.layout;
      services.xserver.xkb.variant = xkb.variant;
    };
}
