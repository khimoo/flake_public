# memex（Obsidian の vault）。同期と Obsidian の仕組みは flake input の memex-nix が持ち、
# ここは場所と、目的（memex_sync、obsidian）が寄与した選択を渡す。
{ pkgs, inputs }:
let
  _VAULT_URL = "git@github.com:khimoo/memex.git";
  _SKELETON_URL = "git@github.com:khimoo/memex-nix.git";
  _skeleton_checkout =
    { user }:
    user.home + "/sagyo/memex-nix";
in
{
  # vault のフォルダは clone が用意する。true にすると clone より先に空のフォルダを作る。
  home =
    {
      user,
      incoming,
      dotfiles_mode,
    }:
    let
      sync = builtins.any (w: w.value.sync or false) incoming;
      obsidian = builtins.any (w: w.value.obsidian or false) incoming;
      root = user.home + "/sagyo/memex";
    in
    {
      imports = [ inputs.memex-nix.homeModules.memex ];
      services.memex.vaultDir = root;
      services.memex.skeletonLinkSource = ((user.home + "/") + dotfiles_mode.links_rel) + "/memex";
      services.memex.sync.enable = sync;
      services.memex.sync.autoSync = sync;
      services.memex.obsidian.enable = obsidian;
    };
  writes =
    {
      user,
      private_repos,
      secrets,
      dotfiles_mode,
    }:
    [
      {
        target = "dotfiles_mode";
        kwargs = {
          name = "memex";
          label = "Memex";
          store = pkgs.memex-vault-skeleton;
          checkout_root = _skeleton_checkout { user = user; };
          checkout_rel = "skeleton";
        };
      }
      {
        target = "private_repos";
        value = {
          url = _VAULT_URL;
          dest = user.home + "/sagyo/memex";
        };
      }
      {
        target = "private_repos";
        value = {
          url = _SKELETON_URL;
          dest = _skeleton_checkout { user = user; };
        };
      }
      {
        target = "secrets";
        value = private_repos.github_secret;
      }
    ];
}
