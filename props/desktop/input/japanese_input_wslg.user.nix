# 利用目的: WSL（WSLg）の GUI アプリ（ng など）で、fcitx5 と Meltype を使う。
# WSLg は Windows の IME を Linux のアプリに渡さず（microsoft/wslg#9）、Wayland の IME プロトコル（text-input-v3）も持たない。
# fcitx5 を X11 だけで動かし、ng（SDL3）は D-Bus で fcitx5 につなぐ（SDL は text-input-v3 が無いと D-Bus の経路に切り替える）。
# Home Manager の fcitx5-daemon は graphical-session.target で起動するが、WSL ではこの target に到達しないので、
# 同じユニットをログイン時（default.target）に起動する。設計は docs/architecture/wsl.md。
# WSL の起動時にユーザーの systemd を動かし、ターミナルを開く前に起動したアプリでも日本語を打てるようにする。
{ user, ... }:
{
  users.users.${user.name}.linger = true;
}
