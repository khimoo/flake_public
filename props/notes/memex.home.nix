# memex（Obsidian の vault）。同期と Obsidian の仕組みは flake input の memex-nix が持ち、
# ここは場所と、目的（memex_sync、obsidian）が寄与した選択を渡す。
# vault のフォルダは clone が用意する。true にすると clone より先に空のフォルダを作る。
{
  config,
  lib,
  pkgs,
  inputs,
  ...
}:
let
  private_repos = import ../personal/private_repos.nix { home = config.home.homeDirectory; };
  _VAULT_URL = "git@github.com:khimoo/memex.git";
  _SKELETON_URL = "git@github.com:khimoo/memex-nix.git";
  _skeleton_checkout =
    { home }:
    home + "/sagyo/memex-nix";
  dotfiles_mode = import ../editor/dotfiles_mode.nix { };
  inherit (config.local.memex) sync obsidian;
  root = config.home.homeDirectory + "/sagyo/memex";
in
{
  # 同期（memex_sync）と Obsidian（obsidian）は、それぞれの機能が true にする。
  options.local.memex = {
    sync = lib.mkOption {
      type = lib.types.bool;
      default = false;
    };
    obsidian = lib.mkOption {
      type = lib.types.bool;
      default = false;
    };
  };
  imports = [ inputs.memex-nix.homeModules.memex ];
  config = {
    services.memex.vaultDir = root;
    services.memex.skeletonLinkSource = ((config.home.homeDirectory + "/") + dotfiles_mode.links_rel) + "/memex";
    services.memex.sync.enable = sync;
    services.memex.sync.autoSync = sync;
    services.memex.obsidian.enable = obsidian;
    local.dotfiles_mode.memex = [
      {
        name = "memex";
        label = "Memex";
        store = pkgs.memex-vault-skeleton;
        checkout_root = _skeleton_checkout { home = config.home.homeDirectory; };
        checkout_rel = "skeleton";
      }
    ];
    local.private_repos.memex = [
      {
        url = _VAULT_URL;
        dest = config.home.homeDirectory + "/sagyo/memex";
      }
      {
        url = _SKELETON_URL;
        dest = _skeleton_checkout { home = config.home.homeDirectory; };
      }
    ];
    local.secrets.memex = [
      private_repos.github_secret
    ];
  };
}
