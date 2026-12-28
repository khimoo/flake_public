{
  config,
  pkgs,
  inputs,
  ...
}:
let
  home = config.home.homeDirectory;
  private_repos = import ../personal/private_repos.nix { inherit home; };
  dotfiles_mode = import ../editor/dotfiles_mode.nix { };
  checkout = "${home}/sagyo/memex-nix";
in
{
  imports = [ inputs.memex-nix.homeModules.default ];
  services.memex = {
    vaultDir = "${home}/sagyo/memex";
    skeletonLinkSource = "${home}/${dotfiles_mode.links_rel}/memex";
  };
  local.dotfiles_mode.memex = [
    {
      name = "memex";
      label = "Memex";
      store = pkgs.memex-vault-skeleton;
      checkout_root = checkout;
      checkout_rel = "skeleton";
    }
  ];
  local.private_repos.memex = [
    {
      url = "git@github.com:khimoo/memex.git";
      dest = config.services.memex.vaultDir;
    }
    {
      url = "git@github.com:khimoo/memex-nix.git";
      dest = checkout;
    }
  ];
  local.secrets.memex = [ private_repos.github_secret ];
}
