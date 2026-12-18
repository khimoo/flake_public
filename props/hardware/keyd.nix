# 手段: evdev レベルのキーコード変換（keyd）。
{ lib }:
{
  needs = [ "nixos_system" ];
  accept =
    {
      extra_keyboards ? { },
      exclude_default_ids ? [ ],
      default_layers ? { },
    }:
    {
      extra_keyboards = extra_keyboards;
      exclude_default_ids = exclude_default_ids;
      default_layers = default_layers;
    };
  nixos =
    { incoming }:
    let
      excluded = [ ];
      default_settings = { };
      keyboards = { };
      loop =
        builtins.foldl'
          (
            acc: w:
            let
              excluded' = acc.excluded;
              default_settings' = acc.default_settings;
              keyboards' = acc.keyboards;
            in
            let
              v = w.value;
              excluded'5 = builtins.foldl' (
                excluded'': dev_id:
                if !(builtins.elem dev_id excluded'') then excluded'' ++ [ dev_id ] else excluded''
              ) excluded' (v.exclude_default_ids);
              default_settings'8 =
                builtins.foldl'
                  (
                    default_settings'': p:
                    let
                      layer = builtins.elemAt p 0;
                      binds = builtins.elemAt p 1;
                    in
                    let
                      default_settings'4 =
                        if !(builtins.hasAttr layer default_settings'') then
                          default_settings'' // { ${layer} = { }; }
                        else
                          default_settings'';
                      default_settings'7 =
                        builtins.foldl'
                          (
                            default_settings'5: p':
                            let
                              key = builtins.elemAt p' 0;
                              action = builtins.elemAt p' 1;
                            in
                            if default_settings'5.${layer} ? ${key} then
                              builtins.throw "keyd: default keyboard key ${layer}.${key} is defined twice"
                            else
                              default_settings'5
                              // {
                                ${layer} = default_settings'5.${layer} // {
                                  ${key} = action;
                                };
                              }
                          )
                          default_settings'4
                          (
                            lib.mapAttrsToList (k: v: [
                              k
                              v
                            ]) binds
                          );
                    in
                    builtins.seq default_settings'7 (default_settings'7)
                  )
                  default_settings'
                  (
                    lib.mapAttrsToList (k: v: [
                      k
                      v
                    ]) v.default_layers
                  );
              keyboards'4 =
                builtins.foldl'
                  (
                    keyboards'': p'':
                    let
                      name = builtins.elemAt p'' 0;
                      kb = builtins.elemAt p'' 1;
                    in
                    if (name == "default") || (builtins.hasAttr name keyboards'') then
                      builtins.throw "keyd: keyboard ${name} is defined twice"
                    else
                      keyboards'' // { ${name} = kb; }
                  )
                  keyboards'
                  (
                    lib.mapAttrsToList (k: v: [
                      k
                      v
                    ]) v.extra_keyboards
                  );
            in
            builtins.seq default_settings'8 (
              builtins.seq keyboards'4 ({
                excluded = excluded'5;
                default_settings = default_settings'8;
                keyboards = keyboards'4;
              })
            )
          )
          ({
            excluded = excluded;
            default_settings = default_settings;
            keyboards = keyboards;
          })
          incoming;
      excluded'6 = loop.excluded;
      default_settings'9 = loop.default_settings;
      keyboards'5 = loop.keyboards;
      keyboards'6 = keyboards'5 // {
        default = {
          ids = [ "*" ] ++ map (dev_id': "-" + dev_id') excluded'6;
          settings = default_settings'9;
        };
      };
    in
    builtins.seq loop ({
      services.keyd = {
        enable = true;
        keyboards = keyboards'6;
      };
    });
}
