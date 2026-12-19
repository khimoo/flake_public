# 手段: Neovim・Niri・Quickshell・kanshi・kitty の設定を、既定の Nix store（OFF）と
# ローカル checkout（ON: Dev モード）の間で個別に切り替える仕組み（docs/howtouse/dotfiles-mode.md）。
# switch 時の activation で全対象を Nix store へ戻し、リモート更新時の設定ズレを防ぐ。
{
  config,
  lib,
  pkgs,
  user,
  ...
}:
let
  checkout = import ./checkout.nix { inherit user; };
  state_dir = user.home + "/.local/state/dotfiles-mode";
  links_dir = state_dir + "/links";
  seen = { };
  raw_items = [ ];
  loop =
    builtins.foldl'
      (
        acc: item:
        let
          seen' = acc.seen;
          raw_items' = acc.raw_items;
        in
        let
          name = item.name;
        in
        if builtins.hasAttr name seen' then
          builtins.throw ("dotfiles_mode: duplicate target " + name)
        else
          let
            seen'' = seen' // {
              ${name} = true;
            };
          in
          if
            (lib.hasPrefix "/" item.checkout_rel)
            || (builtins.elem ".." (lib.splitString "/" item.checkout_rel))
          then
            builtins.throw (
              "dotfiles_mode: checkout_rel must be relative to checkout root: " + item.checkout_rel
            )
          else
            let
              raw_items'' = raw_items' ++ [ item ];
            in
            {
              seen = seen'';
              raw_items = raw_items'';
            }
      )
      ({
        seen = seen;
        raw_items = raw_items;
      })
      (lib.concatLists (builtins.attrValues config.local.dotfiles_mode));
  seen'3 = loop.seen;
  raw_items'3 = loop.raw_items;
  raw_items'4 = lib.sort (
    a: b: if a.order != b.order then a.order < b.order else a.name < b.name
  ) raw_items'3;
  items = [ ];
  items'3 = builtins.foldl' (
    items': item'':
    let
      root = if item''.checkout_root == null then checkout.root else item''.checkout_root;
    in
    if (!(lib.hasPrefix "/" root)) || (builtins.elem ".." (lib.splitString "/" root)) then
      builtins.throw ("dotfiles_mode: invalid checkout root: " + root)
    else
      items'
      ++ [
        {
          name = item''.name;
          label = item''.label;
          store = item''.store;
          dev = (root + "/") + item''.checkout_rel;
          reload = item''.reload;
        }
      ]
  ) items raw_items'4;
  manifest = pkgs.writeText "dotfiles-mode-manifest.json" (
    builtins.toJSON {
      state_dir = state_dir;
      links_dir = links_dir;
      items = items'3;
    }
  );
  app = pkgs.writeShellApplication {
    name = "dotfiles-mode";
    runtimeInputs = [ pkgs.python3 ];
    runtimeEnv = {
      DOTFILES_MODE_MANIFEST = "${manifest}";
    };
    text = (
      lib.concatStrings [
        "exec python3 \""
        "${./dotfiles-mode.py}"
        ''
          " "$@"
        ''
      ]
    );
  };
  act_body = lib.concatStrings [
    "if [ -n \"\${DRY_RUN_CMD:-}\" ]; then\n  "
    app
    "/bin/dotfiles-mode sync-store --dry-run\nelse\n  "
    app
    ''
      /bin/dotfiles-mode sync-store
      fi
    ''
  ];
in
{
  # Dev モードで store と checkout を切り替える設定ファイル。キーは足す機能の名前で、その名前の順に並べる。
  options.local.dotfiles_mode = lib.mkOption {
    default = { };
    type = lib.types.attrsOf (
      lib.types.listOf (
        lib.types.submodule {
          options = {
            name = lib.mkOption { type = lib.types.str; };
            label = lib.mkOption { type = lib.types.str; };
            store = lib.mkOption { type = lib.types.path; };
            checkout_rel = lib.mkOption { type = lib.types.str; };
            reload = lib.mkOption {
              type = lib.types.str;
              default = "none";
            };
            order = lib.mkOption {
              type = lib.types.int;
              default = 50;
            };
            checkout_root = lib.mkOption {
              type = lib.types.nullOr lib.types.str;
              default = null;
            };
          };
        }
      )
    );
  };
  config = {
    home.packages = builtins.seq loop (builtins.seq items'3 [ app ]);
    home.activation.dotfilesMode = lib.hm.dag.entryAfter [ "writeBoundary" ] act_body;
  };
}
