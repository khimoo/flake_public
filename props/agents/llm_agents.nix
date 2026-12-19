{
  nixos =
    { }:
    {
      imports = [ ./llm-agents-cache.nix ];
    };
  home =
    { }:
    {
      imports = [ ./llm-agents-cache.nix ];
    };
}
