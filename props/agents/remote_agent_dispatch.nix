# 手段: 外部の作業環境（Web 版 Gemini の Tasks VM 等）から、Tailscale Funnel（HTTPS）＋1 時間失効 HMAC トークン経由で、
# コマンド実行（--detach 含む）とファイル読み書きを行う薄い HTTP 窓口（127.0.0.1:8785）と、課金枠確認コマンド agent-quota を導入する。
{ lib, pkgs }:
{
  needs = [ "linux" ];
  home =
    { user }:
    let
      env = {
        REMOTE_AGENT_REPO_ROOT = user.home + "/sagyo";
        REMOTE_AGENT_STATE_DIR = user.home + "/.local/state/remote-agent-dispatch";
        REMOTE_AGENT_TAILSCALE_BIN = lib.getExe' pkgs.tailscale "tailscale";
        REMOTE_AGENT_LISTEN = "127.0.0.1:8785";
      };
      dispatch_script = "${../../modules/home-manager/dev/remote-agent-dispatch.py}";
      quota_script = "${../../modules/home-manager/dev/agent-quota.py}";
      deps = [
        pkgs.python3
        pkgs.bash
        pkgs.tailscale
      ];
      dispatch = pkgs.writeShellApplication {
        name = "remote-agent-dispatch";
        runtimeInputs = deps;
        runtimeEnv = env;
        text = (
          lib.concatStrings [
            "exec python3 \""
            dispatch_script
            ''
              " "$@"
            ''
          ]
        );
      };
      mint = pkgs.writeShellApplication {
        name = "remote-agent-token";
        runtimeInputs = deps;
        runtimeEnv = env;
        text = (
          lib.concatStrings [
            "exec python3 \""
            dispatch_script
            ''
              " --mint-token "$@"
            ''
          ]
        );
      };
      quota = pkgs.writeShellApplication {
        name = "agent-quota";
        runtimeInputs = [ pkgs.python3 ];
        runtimeEnv = { };
        text = (
          lib.concatStrings [
            "exec python3 \""
            quota_script
            ''
              " "$@"
            ''
          ]
        );
      };
      dispatch_exe = "${dispatch}/bin/remote-agent-dispatch";
    in
    {
      home.packages = [
        dispatch
        mint
        quota
      ];
      systemd.user.services.remote-agent-dispatch = {
        Unit = {
          Description = "外部作業環境向けコマンド・ファイル操作 HTTP 窓口（127.0.0.1:8785、Tailscale Funnel 背後で動作）";
        };
        Service = {
          ExecStart = "${dispatch_exe} --serve --listen 127.0.0.1:8785";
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
