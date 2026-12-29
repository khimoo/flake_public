{
  config,
  lib,
  pkgs,
  ...
}:
let
  rewriter = import ./rewriter.nix;
  plamo-translate = (import ./plamo.nix { inherit pkgs; }).translate;
  claudish = pkgs.callPackage ./claudish {
    inherit plamo-translate;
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
    home.packages = [
      plamo-translate
      claudish
    ];
    local.claude.settings.translate.hooks = rewriter.claude_hooks {
      inherit claudish;
      plamoTranslate = plamo-translate;
    };
  };
}
