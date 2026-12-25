# 目的: 常駐する Hermes のホストの異常を 1 時間ごとに調べ、スマホの Hermes アプリに 1 度だけ知らせる
# （docs/architecture/hermes-architecture.md の 5 章）。
# 異常を見つけて知らせるのはスクリプトだけで行う。モデルを使う調査は、使い捨てのユーザーで動く別のユニットに分ける。
# Web から来た文章に操られても、Hermes の会話・認証情報・ほかのホストの鍵に触れられないようにするため。
name:
{
  config,
  lib,
  pkgs,
  ...
}:
let
  hermes = import ./hermes.nix { inherit lib; };
  local_llm = import ./local_llm.nix { };
  home = config.home-manager.users.${name};
  state = "/var/lib/hermes-watch";
  provider = hermes.settings.providers.local-qwen4;
  managed = pkgs.writeTextDir "config.yaml" (
    builtins.toJSON (
      hermes.settings
      // {
        model = {
          provider = "local-qwen4";
          default = local_llm.model;
        };
        webapp.enabled = false;
      }
    )
  );
  # 正常に終わり、はっきり「要る」と答えたときだけ、エージェントを起動する。
  needed = pkgs.writeShellScript "hermes-watch-needed" ''
    ${lib.getExe pkgs.curl} --silent --fail --max-time 10 --output /dev/null ${provider.api}/models || exit 1
    ${lib.getExe pkgs.python3} ${./gemini-decide.py} yesno --check-threshold 0.5 \
      --text "$(cat "$CREDENTIALS_DIRECTORY/facts")" \
      'Is at least one of these a software failure whose possible causes are worth looking up?' \
      >&2 || exit 1
  '';
  investigate = pkgs.writeShellScript "hermes-watch-investigate" ''
    exec ${lib.getExe' pkgs.coreutils "timeout"} 900 ${lib.getExe pkgs.hermes-agent} chat -Q --oneshot -t web --max-turns 12 -q \
      "次は NixOS サーバーで見つかった問題です。Web で調べ、考えられる原因と、管理者が次に確かめることを、日本語の 5 行以内で答えてください。

    $(cat "$CREDENTIALS_DIRECTORY/facts")"
  '';
in
{
  systemd.services.hermes-watch = {
    description = "このホストの異常を調べて、スマホの Hermes に知らせる";
    path = [
      pkgs.hermes-agent
      config.systemd.package
    ];
    environment = {
      WATCH_STATE = state;
      WATCH_USER = name;
      WATCH_INVESTIGATE_UNIT = "hermes-watch-investigate.service";
      WATCH_HEALTH_URL = "http://127.0.0.1:${toString hermes.webapp_port}/";
      WATCH_BACKUP_DIR = "${home.xdg.stateHome}/${hermes.backup_dir}";
    };
    serviceConfig = {
      Type = "oneshot";
      StateDirectory = "hermes-watch";
      StateDirectoryMode = "0700";
      ExecStart = "${lib.getExe pkgs.python3} ${./hermes-watch.py}";
    };
  };
  systemd.timers.hermes-watch = {
    description = "このホストの異常を 1 時間ごとに調べる";
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "hourly";
      Persistent = true;
    };
  };

  systemd.services.hermes-watch-investigate = {
    description = "見つかった異常の原因を、隔離した Hermes に Web で調べさせる";
    environment = {
      HOME = "/run/hermes-watch-investigate";
      HERMES_HOME = "/run/hermes-watch-investigate";
      HERMES_MANAGED_DIR = managed;
      GEMINI_DECISIONS_API_KEY_FILE = "%d/google-api-key";
    };
    serviceConfig = {
      Type = "oneshot";
      ExecCondition = needed;
      # 調査に失敗しても異常そのものは知らせるので、新しい異常として数えない。
      ExecStart = "-${investigate}";
      # このファイルは systemd が開いて渡すので、調査する側からは置き場所が見えない。
      StandardOutput = "truncate:${state}/report";
      StandardError = "journal";
      LoadCredential = [
        "facts:${state}/facts"
        "google-api-key:${home.xdg.configHome}/${hermes.google_api_key}"
      ];
      TimeoutStartSec = "20min";
      # 会話も記憶も、終わるたびに消える。
      RuntimeDirectory = "hermes-watch-investigate";
      DynamicUser = true;
      ProtectHome = true;
      ProtectSystem = "strict";
      ProtectProc = "invisible";
      PrivateDevices = true;
      ProtectKernelTunables = true;
      ProtectControlGroups = true;
      RestrictNamespaces = true;
      CapabilityBoundingSet = "";
      SystemCallFilter = [ "@system-service" ];
      MemoryMax = "2G";
      # tailnet・LAN・クラウドのメタデータへは出さない。モデルへは、このホストの Caddy（127.0.0.1）を通る。
      IPAddressDeny = [
        "10.0.0.0/8"
        "100.64.0.0/10"
        "169.254.0.0/16"
        "172.16.0.0/12"
        "192.168.0.0/16"
        "fc00::/7"
        "fe80::/10"
      ];
    };
  };
}
