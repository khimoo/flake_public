{
  nixos =
    { }:
    {
      imports = [ ../../modules/shared/llm-agents-cache.nix ];
    };
  home =
    { }:
    {
      imports = [ ../../modules/shared/llm-agents-cache.nix ];
    };
}
