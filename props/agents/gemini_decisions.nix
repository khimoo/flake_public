# 手段: Gemini Decisions API（gemini-decision-1）を端末やスクリプトから呼ぶ CLI（gemini-decide）を入れる。
# API キーは既定で personal_files が配る ~/.config/gemini/api-key を読み、環境変数や --api-key-file でも切り替えられる。
{ lib, pkgs }:
{
  home =
    { user }:
    let
      app = pkgs.writeShellApplication {
        name = "gemini-decide";
        runtimeInputs = [ pkgs.python3 ];
        runtimeEnv = {
          GEMINI_DECISIONS_DEFAULT_KEY_FILE = user.home + "/.config/gemini/api-key";
        };
        text = (
          lib.concatStrings [
            "exec python3 \""
            "${../../modules/home-manager/dev/gemini-decide.py}"
            ''
              " "$@"
            ''
          ]
        );
      };
    in
    {
      home.packages = [ app ];
    };
}
