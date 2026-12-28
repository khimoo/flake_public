# 目的: 常駐する Hermes が Claude で答えるとき、返信を translate_claude と同じ Gemma 4 で平易な日本語に書き直す。
# 設定 repo（agent_sync）が ~/.claude/settings.json を書くホストでは、translate_claude を使う。
{ lib, pkgs, ... }:
let
  local_llm = import ./local_llm.nix { };
  tailnet_web = import ../network/tailnet_web.nix { inherit lib; };
  plamo-translate = (import ./plamo.nix { inherit pkgs; }).translate;
  claudish = pkgs.callPackage ./claudish {
    inherit plamo-translate;
    url = "http://${tailnet_web.names.local_llm}/v1";
    model = local_llm.gemma_model;
  };
  # 掲示板の住人は aiboard コマンドで投稿し、返信は記録にしか残らない。GPU の順番を待たせると、住人の仕事が止まる。
  hook = command: timeout: {
    hooks = [
      {
        type = "command";
        command = "case \${HERMES_HOME-} in */profiles/aiboard-*) exit 0 ;; esac; exec ${command}";
        inherit timeout;
      }
    ];
  };
in
{
  # 切り替えに使う claudish-ctl。
  home.packages = [ claudish ];
  home.file.".claude/settings.json".text = builtins.toJSON {
    hooks = {
      # Claude に英語で書かせる指示。Hermes は 1 回の返信ごとにセッションを再開するので、再開のときは足さない。
      SessionStart = [ (hook "${plamo-translate}/bin/plamo-translate-hook" 60 // { matcher = "startup|compact"; }) ];
      # 14400 は docs/howtouse/local-llm.md の制限時間。
      MessageDisplay = [ (hook "${claudish}/bin/claudish-hook" 14400) ];
    };
  };
}
