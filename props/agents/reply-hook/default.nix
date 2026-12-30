# 人が読む Claude の文を日本語で見せるフックの入口。claudish（Gemma 4）か plamo-hook（PLaMo）のどちらかに、イベントをそのまま渡す。
# 2 つは、分けて届く返信の扱い、渡す文脈、GPU が空かないときの動きが違うので、「文を訳す」共通の関数にはまとめない。
{
  lib,
  symlinkJoin,
  writeShellApplication,
  coreutils,
  python3,
  claudish,
  # PLaMo のサーバが無いホストでは渡さない。いつも claudish に任せ、切り替えのコマンドも置かない。
  plamo-hook ? null,
}:
let
  inherit (import ../rewriter.nix) caller_timeout_seconds;

  hook = writeShellApplication {
    name = "reply-hook";
    text = ''
      export CLAUDISH_HOOK=${claudish}/bin/claudish-hook
      ${lib.optionalString (plamo-hook != null) "export PLAMO_HOOK=${lib.getExe plamo-hook}"}
      PYTHONPATH=${./shared} exec ${python3.interpreter} -B ${./hook.py}
    '';
  };

  # GPU を待っている返信は会話を止めるので、/translator は使えない。端末からも切り替えられるようにする。
  translator = writeShellApplication {
    name = "claude-translator";
    runtimeInputs = [ coreutils ];
    text = ''
      chosen=$HOME/.claude/translator-plamo
      case "''${1:-}" in
        plamo) touch "$chosen" ;;
        gemma) rm -f "$chosen" ;;
        "") ;;
        *)
          echo "usage: claude-translator [gemma|plamo]" >&2
          exit 2
          ;;
      esac
      if [ -e "$chosen" ]; then echo plamo; else echo gemma; fi
    '';
  };

  command = {
    type = "command";
    command = lib.getExe hook;
  };
  wait_for_rewrite = command // {
    timeout = caller_timeout_seconds;
  };
in
symlinkJoin {
  name = "reply-hook";
  paths = [ hook ] ++ lib.optional (plamo-hook != null) translator;
  # Claude Code の settings.json の hooks。
  passthru.claude_hooks = {
    SessionStart = [
      {
        matcher = "startup|clear|compact";
        hooks = [ command ];
      }
    ];
    MessageDisplay = [ { hooks = [ wait_for_rewrite ]; } ];
    PreToolUse = [
      {
        matcher = "AskUserQuestion|mcp__t3-code__send_to_user";
        hooks = [ wait_for_rewrite ];
      }
    ];
  }
  # ユーザーの発言を訳の文脈として記録するのは PLaMo だけ。
  // lib.optionalAttrs (plamo-hook != null) {
    UserPromptSubmit = [ { hooks = [ command ]; } ];
  };
  meta = {
    description = "Claude Code hook that shows replies in Japanese through claudish or PLaMo";
    mainProgram = "reply-hook";
    platforms = lib.platforms.linux;
  };
}
