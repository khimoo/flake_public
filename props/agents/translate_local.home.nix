# 目的: Claude Code と Hermes（Qwen）の返信を、local.llm.rewriter に書いた OpenAI 互換のモデルで日本語に書き直す。
# translate_claude と translate_hermes は PolyStrata（local_llm）を使うので、それが届かないホストではこちらを選ぶ。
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
  # 既定値はない。translate_local を選んだユーザーに、書き直すモデルを必ず指定させる。
  options.local.llm.rewriter = lib.mkOption {
    type = lib.types.submodule {
      options = {
        url = lib.mkOption { type = lib.types.str; };
        model = lib.mkOption { type = lib.types.str; };
      };
    };
  };
  config = {
    # 設定 repo の claude/commands が PATH から呼ぶ。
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
