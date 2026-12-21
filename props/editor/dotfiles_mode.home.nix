# 手段: Neovim・Niri・Quickshell・kanshi・kitty の設定を、既定の Nix store（OFF）と
# ローカル checkout（ON: Dev モード）の間で個別に切り替える仕組み（docs/howtouse/dotfiles-mode.md）。
# switch 時の activation で全対象を Nix store へ戻し、リモート更新時の設定ズレを防ぐ。
{
  config,
  lib,
  pkgs,
  ...
}:
let
  checkout = import ./checkout.nix { home = config.home.homeDirectory; };
  state_dir = "${config.home.homeDirectory}/.local/state/dotfiles-mode";
  isRelative = path: !lib.hasPrefix "/" path && !builtins.elem ".." (lib.splitString "/" path);
  isAbsolute = path: lib.hasPrefix "/" path && !builtins.elem ".." (lib.splitString "/" path);
  targets = lib.concatLists (builtins.attrValues config.local.dotfiles_mode);
  byName = lib.groupBy (target: target.name) targets;
  itemOf =
    target:
    let
      root = if target.checkout_root == null then checkout.root else target.checkout_root;
    in
    if builtins.length byName.${target.name} > 1 then
      throw "dotfiles_mode: duplicate target ${target.name}"
    else if !isRelative target.checkout_rel then
      throw "dotfiles_mode: checkout_rel must be relative to checkout root: ${target.checkout_rel}"
    else if !isAbsolute root then
      throw "dotfiles_mode: invalid checkout root: ${root}"
    else
      {
        inherit (target)
          name
          label
          store
          reload
          ;
        dev = "${root}/${target.checkout_rel}";
      };
  manifest = pkgs.writeText "dotfiles-mode-manifest.json" (
    builtins.toJSON {
      inherit state_dir;
      links_dir = "${state_dir}/links";
      items = map itemOf (
        lib.sort (a: b: if a.order != b.order then a.order < b.order else a.name < b.name) targets
      );
    }
  );
  app = pkgs.writeShellApplication {
    name = "dotfiles-mode";
    runtimeInputs = [ pkgs.python3 ];
    runtimeEnv.DOTFILES_MODE_MANIFEST = "${manifest}";
    text = ''
      exec python3 "${./dotfiles-mode.py}" "$@"
    '';
  };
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
    home.packages = [ app ];
    home.activation.dotfilesMode = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      if [ -n "''${DRY_RUN_CMD:-}" ]; then
        ${app}/bin/dotfiles-mode sync-store --dry-run
      else
        ${app}/bin/dotfiles-mode sync-store
      fi
    '';
  };
}
