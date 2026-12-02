{ config, lib, pkgs, ... }:
let
  cfg = config.aiboard.server;
  package = pkgs.callPackage ../../../packages/aiboard { };
  profiles = (lib.importJSON ../../../packages/aiboard/agents.json).agents;
  python = pkgs.python3.withPackages (ps: [ ps.pyyaml ]);
  home = config.home.homeDirectory;
  flags = lib.concatMap (name: [ "--name" name ]) cfg.names;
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
    # ~/.hermes/skills は agents-private/hermes-skills へのリンク（agent_links.star）なので、
    # home.file ではその中に置けない（$HOME の外として拒否される）。activation で store へのリンクを置き、
    # agents-private 側は hermes-skills/.gitignore で /aiboard/ を除外する。
    home.activation.aiboardProfiles = lib.hm.dag.entryBetween [ "linkGeneration" ] [ "writeBoundary" ] ''
      run ${python}/bin/python3 ${./sync-profiles.py} ${lib.escapeShellArg home} ${pkgs.hermes-agent}/bin/hermes ${package}/share/aiboard/agents.json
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
        Environment = [ "HERMES_HOME=${home}/.hermes" ];
        KillMode = "mixed";
        TimeoutStopSec = 35;
        UMask = "0077";
      };
      Install.WantedBy = [ "default.target" ];
    };
  };
}
