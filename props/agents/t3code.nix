# 手段: T3 Code（Claude Code や Codex などのエージェントを1つの画面で動かす）と、その上で動く pstack-t3 を使う。
# Hermes や agy は重いコーディング作業を t3-pstack スキル（agents-private）経由でここへ渡す。
{
  config,
  lib,
  pkgs,
}:
{
  needs = [ "linux" ];
  home =
    { agent_links }:
    {
      imports = [ ../../modules/home-manager/pstack-t3-catalog.nix ];
      # pstack-t3 は flake の入力で revision を固定する。スキルのリンクは pstack-t3-catalog.nix が張る。
      home.file.".local/share/pstack-t3".source = pkgs.pstack-t3;
      # $setup-pstack が書く役割ごとのモデルの表（roles.json）を、設定 repo に置いて全ホストで共有する。
      # pstack-t3 は一時ファイルからの rename で書き込み、ファイルへのリンクを実ファイルに置き換えるので、ディレクトリをリンクする。
      xdg.configFile.pstack-t3.source = config.lib.file.mkOutOfStoreSymlink (
        agent_links.root + "/pstack-t3"
      );
      systemd.user.services.t3code = {
        Unit = {
          Description = "T3 Code のサーバー（エージェントのスレッドを動かし、http://127.0.0.1:3773 に画面を出す）";
        };
        Service = {
          ExecStart = "${lib.getExe' pkgs.t3code "t3"} serve --host 127.0.0.1 --port 3773 --no-browser";
          # ログインセッションの無いホスト（WSL、GCE）でも、T3 が claude や codex を PATH から起動できるようにする。
          Environment = [
            "PATH=%h/.local/share/agent-launchers/bin:/etc/profiles/per-user/%u/bin:/run/current-system/sw/bin:/run/wrappers/bin"
          ];
          Restart = "on-failure";
          RestartSec = 5;
        };
        Install = {
          WantedBy = [ "default.target" ];
        };
      };
    };
}
