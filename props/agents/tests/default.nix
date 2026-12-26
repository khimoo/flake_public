# The scripts of the agent components, and the guard of the managed agent skill links.
{
  pkgs,
  named,
  python,
  mockPaths,
  package,
  agentsHome,
  fixtureUsers,
  real,
  ...
}:
{
  agent-sync = python "agent-sync" ./agent-sync.py {
    tools = [
      pkgs.bash
      pkgs.jq
    ];
    args = [
      (pkgs.writeText "agent-sync.sh" (mockPaths "/home/test" (package agentsHome "agent-sync").text))
    ];
    env.packages = [ (package agentsHome "agent-sync") ];
  };

  # Fits the residents' profiles to agents.json, with a fake hermes.
  aiboard-sync-profiles =
    pkgs.runCommand "aiboard-sync-profiles"
      { nativeBuildInputs = [ (pkgs.python3.withPackages (ps: [ ps.pyyaml ])) ]; }
      ''
        cp ${../aiboard/sync-profiles.py} sync-profiles.py
        cp ${./aiboard-sync-profiles.py} test_sync_profiles.py
        python3 -m unittest test_sync_profiles
        touch "$out"
      '';

  claudish-hook =
    let
      plamo-translate = pkgs.callPackage ../../../projects/plamo-translate { };
      claudish = pkgs.callPackage ../claudish {
        inherit plamo-translate;
        model = "model";
        port = 0;
      };
    in
    pkgs.runCommand "claudish-hook"
      {
        nativeBuildInputs = [
          pkgs.python3
          pkgs.jq
          pkgs.curl
        ];
      }
      ''
        python3 -B ${./claudish-hook.py} ${../claudish/hook.py} ${claudish.src} ${plamo-translate}
        touch "$out"
      '';

  alook-open = python "alook-open" ./alook-open.py {
    tools = [
      pkgs.bash
      pkgs.coreutils
      pkgs.util-linux
    ];
    args = [ ../alook-open.sh ];
    env.packages = named "alook-open";
  };

  gemini-decide = python "gemini-decide" ./gemini-decide.py {
    env.GEMINI_DECIDE_UNDER_TEST = ../gemini-decide.py;
  };

  gh-oneshot-token = python "gh-oneshot-token" ./gh-oneshot-token.py {
    tools = [ pkgs.openssl ];
    repo = [ ../gh-oneshot-token.py ];
  };

  # The connection of use_hermes, registered with the hermes that the client installs.
  hermes-register-machine =
    pkgs.runCommand "hermes-register-machine"
      {
        nativeBuildInputs = [
          pkgs.jq
          real.nixos-spin713.pkgs.hermes-agent
        ];
      }
      ''
        export HOME="$TMPDIR" HERMES_PYTHON=${real.nixos-spin713.pkgs.hermes-agent.hermesVenv}/bin/python
        bash -euo pipefail ${./hermes-register-machine.sh} ${../hermes-register-machine.sh}
        touch "$out"
      '';

  # Home Manager may replace a managed agent skill entry only when it is its own link of an earlier or the
  # current generation; anything else stops the switch instead of moving the user's files to .bak.
  home-file-guard =
    pkgs.runCommand "home-file-guard"
      { check = pkgs.writeText "check.sh" fixtureUsers.carol.home.activation.homeFileGuard.data; }
      ''
        . ${./home-file-guard.sh}
        D=.local/share/agent-skills/claude
        ok true first
        ok true
        ok "mkdir -p $D && ln -s $old/$D/poteto-mode $D/poteto-mode"
        ok "mkdir -p $D && ln -s $new/$D/poteto-mode $D/poteto-mode"
        ok "mkdir -p .claude && ln -s $old/.claude/skills .claude/skills"
        ok "mkdir -p .claude && ln -s $new/.claude/skills .claude/skills"
        fails "mkdir -p $D && ln -s /nix/store/0000000000000000000000000000000-home-manager-files/x $D/poteto-mode"
        fails "mkdir -p $D && ln -s $old/$D/arena $D/poteto-mode"
        fails "mkdir -p $D && ln -s $old/$D/poteto-mode $D/poteto-mode" first
        fails "mkdir -p .claude && ln -s $old/.claude/skills .claude/skills" first
        fails "mkdir -p .codex/skills/poteto-mode && echo local > .codex/skills/poteto-mode/SKILL.md"
        test "$(cat "$HOME/.codex/skills/poteto-mode/SKILL.md")" = local
        fails "mkdir -p .codex/skills && ln -s /nix/store/0000000000000000000000000000000-source/skills/arena .codex/skills/arena"
        fails "mkdir -p .codex/skills && ln -s $TMPDIR/elsewhere .codex/skills/how"
        fails "mkdir -p .claude/skills/mine"
        test -d "$HOME/.claude/skills/mine"
        fails "mkdir -p .claude && ln -s $TMPDIR/repo .claude/skills"
        # A link among the ancestors would send the write elsewhere.
        for link in .claude .local .local/share .local/share/agent-skills $D .codex .codex/skills .gemini .gemini/config .gemini/config/skills; do
          destination="$TMPDIR/target$n"
          fails "mkdir -p $destination \$(dirname $link) && ln -s $destination $link"
          test -d "$destination" && test -z "$(ls -A "$destination")"
        done
        touch "$out"
      '';

  llm-fallback-router = python "llm-fallback-router" ./llm-fallback-router.py {
    tools = [
      pkgs.bash
      pkgs.coreutils
      pkgs.curl
      pkgs.jq
    ];
    env = {
      ROUTER_UNDER_TEST = ../llm-fallback-router/router.py;
      COLAB_GLIMMER_UNDER_TEST = ../llm-fallback-router/colab-glimmer.sh;
    };
  };

  hermes-watch = python "hermes-watch" ./hermes-watch.py {
    env.WATCH_UNDER_TEST = ../hermes-watch.py;
  };

  # The generated ~/.pi/agent, loaded by the pi that is installed with it.
  pi = python "pi" ./pi.py {
    tools = [ pkgs.bash ] ++ builtins.filter (p: pkgs.lib.getName p == "pi") fixtureUsers.carol.home.packages;
    env = {
      PI_MODELS_JSON = fixtureUsers.carol.home.file.".pi/agent/models.json".source;
      PI_LOOP_GUARD = fixtureUsers.carol.home.file.".pi/agent/extensions/local-loop-guard.ts".source;
    };
  };

  remote-agent-dispatch = python "remote-agent-dispatch" ./remote-agent-dispatch.py {
    tools = [ pkgs.bash ];
    env = {
      DISPATCH_UNDER_TEST = ../remote-agent-dispatch.py;
      QUOTA_UNDER_TEST = ../agent-quota.py;
    };
  };
}
