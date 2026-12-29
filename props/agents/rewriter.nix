# 部品: 返信を日本語に書き直すフックの待ち時間と、Claude Code への登録。
# claudish（待つ側）と、Claude Code・Hermes（claudish を呼んで待つ側）が読む。
let
  # GPU の順番を待つ claudish を、呼び出し側が打ち切るまでの秒数。
  caller_timeout = 86400;
  # 呼び出し側が先に打ち切ると、返信の最後の部分だけが英語で出る。claudish が先に諦めて、元の返信を全部出す。
  claudish_timeout = 86000;
in
assert claudish_timeout > 0 && claudish_timeout < caller_timeout;
{
  inherit caller_timeout claudish_timeout;

  # Claude Code の settings.json の hooks。
  claude_hooks =
    { claudish, plamoTranslate }:
    let
      plamo = {
        type = "command";
        command = "${plamoTranslate}/bin/plamo-translate-hook";
      };
      rewrite = {
        type = "command";
        command = "${claudish}/bin/claudish-hook";
      };
      wait_for_rewrite = rewrite // {
        timeout = caller_timeout;
      };
    in
    {
      SessionStart = [
        {
          matcher = "startup|clear|compact";
          hooks = [
            plamo
            rewrite
          ];
        }
      ];
      UserPromptSubmit = [ { hooks = [ plamo ]; } ];
      MessageDisplay = [ { hooks = [ wait_for_rewrite ]; } ];
      PreToolUse = [
        {
          matcher = "AskUserQuestion|mcp__t3-code__send_to_user";
          hooks = [ wait_for_rewrite ];
        }
      ];
    };
}
