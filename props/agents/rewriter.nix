let
  caller_timeout = 86400;
  # 呼び出し側が先に打ち切ると、返信の最後の部分だけが英語で出る。claudish が先に諦めて、元の返信を全部出す。
  claudish_timeout = 86000;
in
assert claudish_timeout > 0 && claudish_timeout < caller_timeout;
{
  inherit caller_timeout claudish_timeout;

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
