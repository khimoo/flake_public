{ config, lib, ... }:
let
  inherit (config.local) owner;
  tailnet_web = import ../../props/network/tailnet_web.nix { inherit lib; };
  local_llm = import ../../props/agents/local_llm.nix { };
  ssh = import ../../props/network/ssh.nix { inherit lib; };
  private_repos = import ../../props/personal/private_repos.nix { home = ""; };

  mentions = needles: text: lib.any (needle: lib.hasInfix needle text) needles;
  decode_percent =
    text:
    lib.concatMapStrings (
      part: if builtins.isList part then builtins.fromJSON ''"\u00${builtins.head part}"'' else part
    ) (builtins.split "%([2-7][0-9A-Fa-f])" text);
  normalize_endpoint = text: lib.toLower (decode_percent text);
  mentions_home_models =
    text:
    mentions (map lib.toLower [
      tailnet_web.names.local_llm
      local_llm.router.colab_model
    ]) (normalize_endpoint text);
  rewrites_with_home_models =
    rewriter: mentions_home_models (rewriter.url or "") || mentions_home_models (rewriter.model or "");
  mentions_owner_ssh_keys = mentions (
    map baseNameOf [
      ssh.identity_file
      private_repos.github_secret.path
    ]
  );
  # pkgs.formats で作ったものは、元の値を source.value に持つ。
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
        !mentions_home_models (content (user.home.file.".pi/agent/models.json" or { }))
        && !mentions_home_models (content (user.xdg.configFile."opencode/opencode.json" or { }))
        && !rewrites_with_home_models (user.local.llm.rewriter or { })
        && !lib.any rewrites_with_home_models (
          builtins.filter (package: lib.getName package == "claudish-to-english") user.home.packages
        );
      message = "nixos-work-wsl: the agents of ${name} must not use the models at home from the company PC (a purpose pulled in t3code instead of t3code_standalone, or replies are rewritten there by local.llm.rewriter or translate_hermes)";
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
      assertion = !mentions_owner_ssh_keys config.environment.etc."ssh/ssh_config".text;
      message = "nixos-work-wsl: ssh must not use the owner's LAN or GitHub key on the company PC (a purpose pulled in ssh_route or github_ssh)";
    }
    {
      assertion = !mentions_home_models (content (config.environment.etc."hermes/config.yaml" or { }));
      message = "nixos-work-wsl: Hermes must not use the models at home from the company PC (local.hermes.providers names one)";
    }
  ]
  ++ lib.concatLists (lib.mapAttrsToList per_user config.home-manager.users);
}
