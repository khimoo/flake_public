# 手段: t3code_standalone のエージェントに、service_host(local_llm) のモデルを使わせる（PolyStrata に直接か、Colab を優先するルーター）。
{ lib, ... }:
let
  local_llm = import ./local_llm.nix { };
  tailnet_web = import ../network/tailnet_web.nix { inherit lib; };
  server = "http://${tailnet_web.names.local_llm}";
  models = lib.mapAttrs (
    _: name: {
      inherit name;
      contextWindow = local_llm.context_length;
    }
  );
in
{
  local.llm = {
    providers = {
      polystrata = {
        name = "PolyStrata (local)";
        baseUrl = "${server}/v1";
        models = models { ${local_llm.model} = "Qwen4 35B-A3B GSQ-RCO IQ3_XXS (local)"; };
      };
      local-router = {
        name = "Colab Glimmer -> Local Qwen4 Router";
        baseUrl = "${server}${local_llm.router.path}/v1";
        models = models {
          ${local_llm.router.auto_model} = "Muse Glimmer 1.5 (Colab) -> Qwen4 35B (local fallback)";
          ${local_llm.router.colab_model} = "Muse Glimmer 1.5 (Colab only)";
        };
      };
    };
    titleModel = "polystrata/${local_llm.model}#low";
  };
}
