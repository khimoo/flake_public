# 手段: 設定 repo を、持ち主の GitHub の鍵で clone して編集できるようにする。
{ config, lib, ... }:
let
  agent_links = import ./agent_links.nix {
    inherit lib;
    root = config.local.owner.agent_config_root;
    home = config.home.homeDirectory;
  };
  private_repos = import ../personal/private_repos.nix { home = config.home.homeDirectory; };
  # 社用の deploy key で手で clone するときは、agent_config_repo を書かず、自動の clone をさせない（docs/architecture/wsl.md）。
  url = config.local.owner.agent_config_repo or null;
in
{
  local.private_repos.agent_checkout = lib.optional (url != null) {
    inherit url;
    dest = agent_links.root;
  };
  local.secrets.agent_checkout = lib.optional (url != null) private_repos.github_secret;
}
