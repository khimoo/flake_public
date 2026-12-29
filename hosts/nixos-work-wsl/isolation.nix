# 会社 PC の WSL には、自宅への接続経路と、持ち主の秘密・鍵・Git の identity を入れない（docs/architecture/wsl.md）。
# 利用目的を足した結果これらが入ったら、黙って入れずに評価を止める。
{ config, lib, ... }:
let
  inherit (config.local) owner;
  tailnet_web = import ../../props/network/tailnet_web.nix { inherit lib; };
  local_llm = import ../../props/agents/local_llm.nix { };

  mentions = needles: text: lib.any (needle: lib.hasInfix needle text) needles;
  # 自宅のモデルの接続先と、Colab を起動するモデル。
  home_models = mentions [
    tailnet_web.names.local_llm
    local_llm.router.colab_model
  ];
  # 生成するファイルの中身。pkgs.formats で作ったものは、元の値を source.value に持つ。
  content = file: builtins.toJSON (file.source.value or file.text or null);
  declares = lib.any (items: items != [ ]);

  per_user = name: user: [
    {
      assertion =
        !declares (lib.attrValues (user.local.secrets or { }))
        && !lib.hasInfix "SOPS_AGE_KEY_FILE" (user.home.activation.secrets.data or "");
      message = "nixos-work-wsl: ${name} must not decrypt the owner's secrets on the company PC (a purpose pulled in local.secrets, e.g. personal_files)";
    }
    {
      assertion =
        !declares (lib.attrValues (user.local.private_repos or { }))
        && !lib.any (package: lib.getName package == "clone-repos") user.home.packages;
      message = "nixos-work-wsl: ${name} must not clone private repositories with the owner's GitHub key on the company PC (a purpose pulled in local.private_repos, e.g. agent_config)";
    }
    {
      assertion =
        (user.programs.git.settings.user.name or null) != owner.git_username
        && (user.programs.git.settings.user.email or null) != owner.git_email;
      message = "nixos-work-wsl: ${name} must not commit as the repository owner on the company PC (a purpose pulled in git_identity)";
    }
    {
      assertion =
        !home_models (content (user.home.file.".pi/agent/models.json" or { }))
        && !home_models (content (user.xdg.configFile."opencode/opencode.json" or { }));
      message = "nixos-work-wsl: the agents of ${name} must not use the models at home from the company PC (a purpose pulled in t3code instead of t3code_standalone)";
    }
  ];
in
{
  assertions = [
    {
      assertion = !config.services.openssh.enable;
      message = "nixos-work-wsl: sshd must not run on the company PC (a purpose pulled in ssh_server)";
    }
    {
      assertion = !config.services.tailscale.enable;
      message = "nixos-work-wsl: tailscale must not run on the company PC (a purpose pulled in tailscale, e.g. through find_home_server)";
    }
    {
      assertion = !config.nix.distributedBuilds;
      message = "nixos-work-wsl: builds must not be sent home from the company PC (a purpose pulled in remote_build)";
    }
    {
      # 設定 repo を読むだけの deploy key（id_agents_private、follow_agent_config）は許す。
      assertion =
        !mentions [
          "id_lan"
          "id_github"
        ] config.environment.etc."ssh/ssh_config".text;
      message = "nixos-work-wsl: ssh must not use the owner's LAN or GitHub key on the company PC (a purpose pulled in ssh_route or github_ssh)";
    }
    {
      assertion = !home_models (content (config.environment.etc."hermes/config.yaml" or { }));
      message = "nixos-work-wsl: Hermes must not use the models at home from the company PC (local.hermes.providers names one)";
    }
  ]
  ++ lib.concatLists (lib.mapAttrsToList per_user config.home-manager.users);
}
