# memex（Obsidian の vault）。同期と Obsidian の仕組みは flake input の memex-nix が持ち、
# ここは場所と、目的（memex_sync、obsidian）が寄与した選択を渡す。
# vault のフォルダは clone が用意する。true にすると clone より先に空のフォルダを作る。
{
  config,
  lib,
  pkgs,
  inputs,
  user,
  ...
}:
let
  private_repos = import ../personal/private_repos.nix { inherit user; };
  _VAULT_URL = "git@github.com:khimoo/memex.git";
  _SKELETON_URL = "git@github.com:khimoo/memex-nix.git";
  _skeleton_checkout =
    { user }:
    user.home + "/sagyo/memex-nix";
  dotfiles_mode = import ../editor/dotfiles_mode.nix { };
  inherit (config.local.memex) sync obsidian;
  root = user.home + "/sagyo/memex";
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
    services.memex.skeletonLinkSource = ((user.home + "/") + dotfiles_mode.links_rel) + "/memex";
    services.memex.sync.enable = sync;
    services.memex.sync.autoSync = sync;
    services.memex.obsidian.enable = obsidian;
    local.dotfiles_mode.memex = [
      {
        name = "memex";
        label = "Memex";
        store = pkgs.memex-vault-skeleton;
        checkout_root = _skeleton_checkout { user = user; };
        checkout_rel = "skeleton";
      }
    ];
    local.private_repos.memex = [
      {
        url = _VAULT_URL;
        dest = user.home + "/sagyo/memex";
      }
      {
        url = _SKELETON_URL;
        dest = _skeleton_checkout { user = user; };
      }
    ];
    local.secrets.memex = [
      private_repos.github_secret
    ];
  };
}
