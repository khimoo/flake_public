# 手段: evdev レベルのキーコード変換（keyd）。
{ config, lib, ... }:
let
  contributions = lib.concatLists (builtins.attrValues config.local.keyd);
  # 二つの定義を合わせる。同じ名前を両方が決めていたら、後の定義で黙って上書きせずに止める。
  disjointUnion =
    what: a: b:
    let
      twice = builtins.attrNames (builtins.intersectAttrs a b);
    in
    if twice != [ ] then throw "keyd: ${what (builtins.head twice)} is defined twice" else a // b;
  defaultLayers = builtins.foldl' (
    layers: contribution:
    layers
    // builtins.mapAttrs (
      layer: disjointUnion (key: "default keyboard key ${layer}.${key}") (layers.${layer} or { })
    ) contribution.default_layers
  ) { } contributions;
  excluded = lib.unique (lib.concatMap (c: c.exclude_default_ids) contributions);
in
{
  # キーボードを使う機能ごとの寄与。既定のキーボード（ids = *）の層と除外する ID、別のキーボードの定義。
  # キーは寄与する機能の名前で、その名前の順に合わせる。
  options.local.keyd = lib.mkOption {
    default = { };
    type = lib.types.attrsOf (
      lib.types.listOf (
        lib.types.submodule {
          options = {
            extra_keyboards = lib.mkOption {
              type = lib.types.attrs;
              default = { };
            };
            exclude_default_ids = lib.mkOption {
              type = lib.types.listOf lib.types.str;
              default = [ ];
            };
            default_layers = lib.mkOption {
              type = lib.types.attrs;
              default = { };
            };
          };
        }
      )
    );
  };
  config.services.keyd = {
    enable = true;
    keyboards = builtins.foldl' (disjointUnion (name: "keyboard ${name}")) {
      default = {
        ids = [ "*" ] ++ map (id: "-${id}") excluded;
        settings = defaultLayers;
      };
    } (map (c: c.extra_keyboards) contributions);
  };
}
