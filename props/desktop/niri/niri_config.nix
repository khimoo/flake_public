# 手段: Niri の生成設定（~/.config/niri/generated.kdl）を組み立てる。
# XKB・環境変数・各機能コンポーネントの寄与（writes）だけを generated.kdl へ集約し、
# 基本の操作・見た目・個人のキーバインドはホーム側の config.kdl（dotfiles-mode 経由）へ寄せる。
{ config, lib }:
let
  _CONFIG_FILE = "modules/home-manager/gui/niri/config.kdl";
  quote =
    text:
    "\""
    + builtins.replaceStrings [ "\"" ] [ "\\\"" ] (builtins.replaceStrings [ "\\" ] [ "\\\\" ] text)
    + "\"";
  block = name: nodes: "${name} {\n${lib.concatMapStrings (node: "    ${node}\n") nodes}}\n";
  optionalBlock = name: nodes: lib.optionalString (nodes != [ ]) (block name nodes);
  generated =
    { xkb, incoming }:
    let
      contributions = map (w: w.value) incoming;
      collect = field: lib.concatMap (c: c.${field}) contributions;
      binds = collect "binds";
      keys = map (bind: builtins.head (lib.splitString " " bind)) binds;
      boundTwice = lib.findFirst (key: lib.count (k: k == key) keys > 1) null keys;
      environment =
        lib.foldl'
          (
            env: c:
            lib.foldl' (
              env': name:
              if env' ? ${name} && env'.${name} != c.environment.${name} then
                throw "niri_config: environment ${name} is written with different values"
              else
                env' // { ${name} = c.environment.${name}; }
            ) env (builtins.attrNames c.environment)
          )
          {
            NIXOS_OZONE_WL = "1";
            XCURSOR_SIZE = "24";
            XCURSOR_THEME = "Adwaita";
            XMODIFIERS = "@im=fcitx";
          }
          contributions;
      layout =
        "layout ${quote xkb.layout}"
        + lib.optionalString (xkb.variant != "") "; variant ${quote xkb.variant}";
      recentWindows = collect "recent_windows_binds";
    in
    if boundTwice != null then
      throw "niri_config: the key ${boundTwice} is bound twice"
    else
      lib.concatStrings (
        [
          ''
            // このファイルは purposes が生成する（props/desktop/niri/niri_config.nix）。
          ''
          (block "cursor" [
            "xcursor-theme \"Adwaita\""
            "xcursor-size 24"
          ])
          # 通知デーモンやシステムトレイから非フォーカスのアプリへフォーカスを移す xdg-activation を許可する。
          (block "debug" [ "honor-xdg-activation-with-invalid-serial" ])
          (block "input" ([ "keyboard { xkb { ${layout}; }; }" ] ++ collect "input"))
          (block "environment" (
            map (name: "${name} ${quote environment.${name}}") (builtins.attrNames environment)
          ))
          (optionalBlock "animations" (collect "animations"))
          (optionalBlock "binds" binds)
          (optionalBlock "switch-events" (collect "switch_events"))
          (optionalBlock "overlay" (collect "overlay"))
          (lib.optionalString (recentWindows != [ ]) ''
            recent-windows {
                binds {
            ${lib.concatMapStrings (node: "        ${node}\n") recentWindows}    }
            }
          '')
        ]
        ++ map (argv: "spawn-at-startup ${builtins.concatStringsSep " " (map quote argv)}\n") (
          collect "startup"
        )
        ++ map (node: "${node}\n") (
          collect "workspaces" ++ collect "outputs" ++ collect "window_rules" ++ collect "layer_rules"
        )
      );
in
{
  needs = [ "nixos_system" ];
  accept =
    {
      input ? [ ],
      animations ? [ ],
      binds ? [ ],
      recent_windows_binds ? [ ],
      startup ? [ ],
      window_rules ? [ ],
      layer_rules ? [ ],
      workspaces ? [ ],
      outputs ? [ ],
      switch_events ? [ ],
      overlay ? [ ],
      environment ? { },
    }:
    {
      input = input;
      animations = animations;
      overlay = overlay;
      binds = binds;
      recent_windows_binds = recent_windows_binds;
      startup = startup;
      window_rules = window_rules;
      layer_rules = layer_rules;
      workspaces = workspaces;
      outputs = outputs;
      switch_events = switch_events;
      environment = environment;
    };
  writes =
    { dotfiles_mode }:
    [
      {
        target = "dotfiles_mode";
        kwargs = {
          name = "niri";
          label = "Niri";
          store = "${../../.. + "/${_CONFIG_FILE}"}";
          checkout_rel = _CONFIG_FILE;
          reload = "niri";
          order = 10;
        };
      }
    ];
  home =
    {
      user,
      dotfiles_mode,
      xkb,
      incoming,
    }:
    {
      # 既定は Nix store、Dev モード ON 時だけ checkout を指す（docs/howtouse/dotfiles-mode.md）。
      xdg.configFile."niri/config.kdl".source = config.lib.file.mkOutOfStoreSymlink (
        ((user.home + "/") + dotfiles_mode.links_rel) + "/niri"
      );
      xdg.configFile."niri/generated.kdl".text = generated { inherit xkb incoming; };
    };
}
