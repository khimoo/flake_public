{
  config,
  lib,
  pkgs,
  ...
}:
let
  claudish = pkgs.callPackage ./claudish {
    inherit (config.local.llm.rewriter) url model;
  };
in
{
  options.local.llm.rewriter = lib.mkOption {
    type = lib.types.submodule {
      options = {
        url = lib.mkOption { type = lib.types.str; };
        model = lib.mkOption { type = lib.types.str; };
      };
    };
    description = "claudish が返信の書き直しに使う、OpenAI 互換のサーバーとモデル";
  };
  config = {
    home.packages = [ claudish ];
    local.claude.settings.translate.hooks =
      (pkgs.callPackage ./reply-hook { inherit claudish; }).claude_hooks;
  };
}
