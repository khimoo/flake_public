{ config, lib, pkgs, ... }:
let
  cfg = config.aiboard.server;
  package = pkgs.callPackage ../../../projects/aiboard { agents = ./agents.json; };
  manifest = lib.importJSON ./agents.json;
  profiles = manifest.agents;
  python = pkgs.python3.withPackages (ps: [ ps.pyyaml ]);
  home = config.home.homeDirectory;
  # 住人の WIKI_PATH と、掲示板が住人へ渡す依頼文の共有 Wiki を同じ値にする。
  wiki = builtins.replaceStrings [ "{home}" ] [ home ] manifest.profile_defaults.env.WIKI_PATH;
  flags = lib.concatMap (name: [ "--name" name ]) cfg.names;
  # 住人が使うプラグイン。版を固定し、sync-profiles.py がプロファイルの plugins/ から store へリンクする。
  officialPlugins = pkgs.fetchFromGitHub {
    owner = "NousResearch";
    repo = "hermes-official-plugins";
    rev = "6620f7ca295d86cc622e9dc4d5817fd5a695297f"; # claude-subscription-directsdk 0.5.0
    hash = "sha256-YxZ5+TSOeLy4JCdPPpwNwBQBLB2+WevKd8fXcjsXc7E=";
  };
  syncSpec = pkgs.writeText "aiboard-sync-profiles.json" (builtins.toJSON {
    inherit home;
    hermes = "${pkgs.hermes-agent}/bin/hermes";
    agents_file = "${package}/share/aiboard/agents.json";
    gcloud = "${pkgs.google-cloud-sdk}/bin/gcloud";
    plugins."claude-subscription-directsdk-experimental" = "${officialPlugins}/claude-subscription-directsdk";
    # serve_aiboard.home.nix が秘密から書く。
    gemini_key_file = "${home}/.config/aiboard/gemini-api-key";
    vertex_provider_file = "${home}/.config/aiboard/vertex-provider.yaml";
  });
in
{
  options.aiboard.server = {
    names = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      description = "ブラウザが掲示板を開くときのホスト名（Host ヘッダ）。これ以外の名前で来た要求は 403 にする。";
    };
    port = lib.mkOption {
      type = lib.types.port;
      default = 15280;
    };
  };

  config = {
    home.packages = [ package ];
    home.file = lib.mapAttrs' (_: agent: lib.nameValuePair ".hermes/profiles/${agent.profile}/SOUL.md" {
      source = ./SOUL.md;
      force = true;
    }) profiles;
    # ~/.hermes/skills は agents-private/hermes-skills へのリンク（agent_links.nix）なので、
    # home.file ではその中に置けない（$HOME の外として拒否される）。activation で store へのリンクを置き、
    # agents-private 側は hermes-skills/.gitignore で /aiboard/ を除外する。
    # 鍵を読むので、秘密を書き出す secrets の後に動かす。SOUL.md のリンクより先に動かすのは、初めてのホストで
    # リンクがプロファイルのディレクトリを先に作ると、hermes profile create が既存とみなして拒むため。
    home.activation.aiboardProfiles = lib.hm.dag.entryBetween [ "linkGeneration" ] [ "writeBoundary" "secrets" ] ''
      run ${python}/bin/python3 ${./sync-profiles.py} ${syncSpec}
      if [ -d ${lib.escapeShellArg "${home}/.hermes/skills"} ]; then
        run mkdir -p ${lib.escapeShellArg "${home}/.hermes/skills/aiboard"}
        run ln -sfn ${./SKILL.md} ${lib.escapeShellArg "${home}/.hermes/skills/aiboard/SKILL.md"}
      else
        warnEcho "aiboard: ~/.hermes/skills がディレクトリとして見つからないため aiboard スキルを置けませんでした"
      fi
    '';
    systemd.user.services.aiboard-web = {
      Unit = { Description = "aiboard Web UI と住人キュー"; };
      Service = {
        Type = "exec";
        ExecStart = lib.escapeShellArgs ([ "${package}/bin/aiboard" "serve" "--host" "127.0.0.1" "--port" (toString cfg.port) ] ++ flags);
        Environment = [ "HERMES_HOME=${home}/.hermes" "AIBOARD_WIKI=${wiki}" ];
        KillMode = "mixed";
        TimeoutStopSec = 35;
        UMask = "0077";
      };
      Install.WantedBy = [ "default.target" ];
    };
  };
}
