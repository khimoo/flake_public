{ pkgs, ... }:
let
  local_llm = import ./local_llm.nix { };
  claudish = pkgs.callPackage ./claudish {
    url = "http://127.0.0.1:${toString local_llm.port}/v1";
    model = local_llm.gemma_model;
  };
  reply-hook = pkgs.callPackage ./reply-hook {
    inherit claudish;
    plamo-hook = pkgs.callPackage ./plamo-hook {
      plamo-translate = (import ./plamo.nix { inherit pkgs; }).translate;
    };
  };
in
{
  home.packages = [
    claudish
    reply-hook
  ];
  local.claude.settings.translate.hooks = reply-hook.claude_hooks;
}
