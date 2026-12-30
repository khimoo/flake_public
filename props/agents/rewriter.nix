let
  caller_timeout_seconds = 86400;
  # 呼び出し側が先に打ち切ると、返信の最後の部分だけが英語で出る。claudish が先に諦めて、元の返信を全部出す。
  claudish_timeout_seconds = 86000;
in
assert claudish_timeout_seconds > 0 && claudish_timeout_seconds < caller_timeout_seconds;
{
  inherit caller_timeout_seconds claudish_timeout_seconds;
}
