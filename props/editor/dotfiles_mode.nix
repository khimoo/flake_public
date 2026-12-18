# 手段: Neovim・Niri・Quickshell・kanshi・kitty の設定を、既定の Nix store（OFF）と
# ローカル checkout（ON: Dev モード）の間で個別に切り替える仕組み（docs/howtouse/dotfiles-mode.md）。
# switch 時の activation で全対象を Nix store へ戻し、リモート更新時の設定ズレを防ぐ。
{ lib, pkgs }:
{
  public =
    { }:
    {
      links_rel = ".local/state/dotfiles-mode/links";
    };
  accept =
    {
      name,
      label,
      store,
      checkout_rel,
      reload ? "none",
      order ? 50,
      checkout_root ? null,
    }:
    {
      name = name;
      label = label;
      store = store;
      checkout_rel = checkout_rel;
      checkout_root = checkout_root;
      reload = reload;
      order = order;
    };
  home =
    {
      user,
      checkout,
      incoming,
    }:
    let
      state_dir = user.home + "/.local/state/dotfiles-mode";
      links_dir = state_dir + "/links";
      seen = { };
      raw_items = [ ];
      loop =
        builtins.foldl'
          (
            acc: w:
            let
              seen' = acc.seen;
              raw_items' = acc.raw_items;
            in
            let
              item = w.value;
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
          incoming;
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
            "${../../modules/home-manager/dev/dotfiles-mode.py}"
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
    builtins.seq loop (
      builtins.seq items'3 ({
        home.packages = [ app ];
        home.activation.dotfilesMode = lib.hm.dag.entryAfter [ "writeBoundary" ] act_body;
      })
    );
}
