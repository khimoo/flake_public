{
  lib,
  pkgs,
  holds,
  named,
  python,
  mockPaths,
  package,
  inputs,
  agentsHome,
  fixtureUsers,
  localAiHost,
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
    env = {
      packages = [ (package agentsHome "agent-sync") ];
      HERMES = lib.getExe real.nixos-spin713.pkgs.hermes-agent;
      PYTHONPATH = "${pkgs.python3Packages.pyyaml}/${pkgs.python3.sitePackages}";
    };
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
      claudish = pkgs.callPackage ../claudish {
        model = "model";
        url = "http://127.0.0.1:0/v1";
      };
    in
    pkgs.runCommand "claudish-hook"
      {
        nativeBuildInputs = [
          pkgs.python3
          pkgs.jq
          pkgs.curl
        ];
        env.PYTHONPATH = "${../reply-hook/shared}";
      }
      ''
        python3 -B ${./claudish-hook.py} ${../claudish/hook.py} ${claudish.src}
        touch "$out"
      '';

  plamo-hook = python "plamo-hook" ./plamo-hook.py {
    env.PYTHONPATH = "${
      (import ../plamo.nix { inherit pkgs; }).translate.library
    }/lib:${../plamo-hook}:${../reply-hook/shared}";
  };

  reply-hook = python "reply-hook" ./reply-hook.py {
    args = [ ../reply-hook/hook.py ];
    env.PYTHONPATH = "${../reply-hook/shared}";
  };

  alook-open = python "alook-open" ./alook-open.py {
    tools = [
      pkgs.bash
      pkgs.coreutils
      pkgs.util-linux
    ];
    args = [ ../alook-open.sh ];
    env.packages = named "alook-open";
  };

  codex-launch = python "codex-launch" ./codex-launch.py { repo = [ ../codex-launch.py ]; };

  # The GPU tasks of the agents and their callers, with the real queue, fake model servers and a fake GPU.
  gpu-queue-agents =
    let
      plamo = import ../plamo.nix { inherit pkgs; };
      plamo-hook = pkgs.callPackage ../plamo-hook { plamo-translate = plamo.translate; };
      local_llm = import ../local_llm.nix { };
      polystrata = pkgs.callPackage ../polystrata {
        engine = "rdna2";
        qwenModel = local_llm.model;
        gemmaModel = local_llm.gemma_model;
        contextLength = 131072;
        loadVramMib = local_llm.load_vram_mib;
        reserveVramMib = local_llm.reserve_vram_mib;
        kvBlockCache = true;
      };
    in
    pkgs.testers.runNixOSTest {
      name = "gpu-queue-agents";
      nodes.machine =
        { lib, pkgs, ... }:
        {
          imports = [ inputs.home-manager.nixosModules.home-manager ];
          environment.systemPackages = [ pkgs.python3 ];
          security.sudo.wheelNeedsPassword = false;
          users.users = {
            alice = {
              isNormalUser = true;
              uid = 1000;
              extraGroups = [ "wheel" ];
              linger = true;
            };
            polystrata = {
              isSystemUser = true;
              group = "polystrata";
            };
          };
          users.groups.polystrata = { };
          systemd.tmpfiles.rules = [
            "d /run/gpu"
            "f /run/gpu/mem_info_vram_total 0644 - - - ${toString (8176 * 1024 * 1024)}"
            "f /run/gpu/mem_info_vram_used 0666 - - - 0"
            "d /run/fake 0777"
            "f /run/fake/events 0666"
          ];
          systemd.services.polystrata = {
            wantedBy = [ "multi-user.target" ];
            preStart = ''
              echo download >>/run/fake/events
              while [ -e /run/fake/hold-download ]; do sleep 0.02; done
            '';
            serviceConfig = {
              User = "polystrata";
              ExecStart = lib.escapeShellArgs [
                (lib.getExe polystrata.pyEnv)
                "-B"
                ./gpu_queue/polystrata_engine.py
                polystrata.terminal
                local_llm.engine_port
                local_llm.model
                "qwen4exp"
                local_llm.gemma_model
                "gemma4"
              ];
            };
          };
          home-manager = {
            useGlobalPkgs = true;
            useUserPackages = true;
            users.alice = {
              imports = [
                ../local_llm.home.nix
                ../../system/gpu_queue.home.nix
              ];
              home.stateVersion = "25.11";
              local.gpuQueue = {
                device = "/run/gpu";
                tasks = {
                  batch = {
                    command = [
                      (lib.getExe pkgs.bash)
                      "-c"
                    ];
                    requiredVramMiB = 4000;
                  };
                  ${plamo.gpu_task} = {
                    command = [
                      (lib.getExe (
                        pkgs.callPackage ../plamo_8b.nix {
                          server = pkgs.writeShellScript "llama-server" "exec ${lib.getExe pkgs.python3} ${./gpu_queue/llama_server.py} ${toString plamo.gpu_port} GPUで訳しました。";
                        }
                      ))
                    ];
                    requiredVramMiB = 4000;
                  };
                };
              };
            };
          };
        };
      testScript = ''
        machine.wait_for_unit("user@1000.service")
        machine.wait_for_unit("home-manager-alice.service")
        machine.wait_for_unit("polystrata.service")
        alice = "su - alice -c 'export XDG_RUNTIME_DIR=/run/user/1000; {}'".format
        # At the first boot, the user manager can start before Home Manager has linked the units.
        machine.succeed(alice("systemctl --user daemon-reload; systemctl --user start polystrata-gate"))
        machine.succeed(alice("python3 -B ${./gpu_queue}/plamo.py ${pkgs.lib.getExe plamo-hook} ${toString plamo.gpu_port} ${toString plamo.cpu_port}"), timeout=60)
        machine.succeed(
            alice("python3 -B ${./gpu_queue}/polystrata.py ${toString local_llm.port} ${toString local_llm.engine_port} ${local_llm.model} ${local_llm.gemma_model}"),
            timeout=120,
        )
      '';
    };

  gemini-decide = python "gemini-decide" ./gemini-decide.py {
    env.GEMINI_DECIDE_UNDER_TEST = ../gemini-decide.py;
  };

  gh-oneshot-token = python "gh-oneshot-token" ./gh-oneshot-token.py {
    tools = [ pkgs.openssl ];
    repo = [ ../gh-oneshot-token.py ];
  };

  hermes-claudish =
    let
      hermes = real.nixos-spin713.pkgs.hermes-agent;
    in
    pkgs.runCommand "hermes-claudish"
      { HERMES_BUNDLED_PLUGINS = "${hermes}/share/hermes-agent/plugins"; }
      ''
        export HOME="$TMPDIR"
        ${hermes.hermesVenv}/bin/python -B ${./hermes-claudish.py}
        touch "$out"
      '';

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

  local-ai-agents = holds "local-ai-agents" (
    let
      user = localAiHost.home-manager.users.nixos;
      services = user.systemd.user.services;
      hermes = localAiHost.environment.etc."hermes/config.yaml".source.value;
      pi = builtins.fromJSON user.home.file.".pi/agent/models.json".text;
      claudish = lib.findFirst (p: lib.getName p == "claudish-to-english") { } user.home.packages;
      hooks = user.local.claude.settings.translate.hooks;
      server = "http://127.0.0.1:11434/v1";
      rejects_rewriter =
        rewriter:
        let
          isolation = import ../../../hosts/nixos-work-wsl/isolation.nix {
            inherit lib;
            config = lib.recursiveUpdate localAiHost {
              home-manager.users.nixos.local.llm = { inherit rewriter; };
            };
          };
        in
        lib.any (
          a: !a.assertion && lib.hasInfix "must not use the models at home" a.message
        ) isolation.assertions;
    in
    {
      "the host passes the assertions of the company PC" =
        builtins.filter (a: !a.assertion) localAiHost.assertions == [ ];
      "the company PC rejects the models at home in any spelling of their address" =
        builtins.all rejects_rewriter
          [
            { url = "http://LLM.HOME.ARPA/v1"; }
            { url = "http://%6c%6c%6d%2ehome%2earpa/v1"; }
            { url = "http://%4C%4C%4D%2Ehome.arpa./v1"; }
            { model = "COLAB-GLIMMER"; }
          ];
      "T3 Code runs, and Pi uses only the declared model server" =
        services ? t3code && lib.mapAttrsToList (_: p: p.baseUrl) pi.providers == [ server ];
      "Hermes runs without its Webapp and without secrets, and uses only the declared model server" =
        services ? hermes-agent
        && !(services.hermes-agent.Service ? EnvironmentFile)
        && !hermes.webapp.enabled
        && lib.mapAttrsToList (_: p: p.api) hermes.providers == [ server ];
      "Claude Code and Hermes wait 24 hours for a rewrite, and claudish gives up before them" =
        hermes.agent.gateway_timeout == 86400
        && builtins.all (group: builtins.all (hook: hook.timeout == 86400) group.hooks) (
          hooks.MessageDisplay ++ hooks.PreToolUse
        )
        && claudish.timeoutSeconds < 86400;
      "the agent config follows its repository" =
        services ? follow-agent-config && user.systemd.user.timers ? follow-agent-config;
      "the models of the pstack roles stay on the host" =
        !(user.xdg.configFile ? pstack-t3) && fixtureUsers.carol.xdg.configFile ? pstack-t3;
    }
  );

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

  hermes-task = python "hermes-task" ./hermes-task.py {
    env = {
      TASK_UNDER_TEST = ../hermes-task.py;
      COLLECT_UNDER_TEST = ../hermes-task-collect.py;
      FORMAT_UNDER_TEST = ../hermes_memex_format.py;
    };
  };

  hermes-watch = python "hermes-watch" ./hermes-watch.py {
    env.WATCH_UNDER_TEST = ../hermes-watch.py;
  };

  # The generated ~/.pi/agent, loaded by the pi that is installed with it.
  pi = python "pi" ./pi.py {
    tools = [
      pkgs.bash
    ]
    ++ builtins.filter (p: pkgs.lib.getName p == "pi") fixtureUsers.carol.home.packages;
    env = {
      PI_MODELS_JSON = fixtureUsers.carol.home.file.".pi/agent/models.json".source;
      PI_LOOP_GUARD = fixtureUsers.carol.home.file.".pi/agent/extensions/local-loop-guard.ts".source;
    };
  };

  t3-pstack-run = python "t3-pstack-run" ./t3-pstack-run.py {
    tools = [
      pkgs.bash
      pkgs.git
      pkgs.jq
    ];
    args = [ ../t3-pstack-run.sh ];
    env.packages = named "t3-pstack-run";
  };

  remote-agent-dispatch = python "remote-agent-dispatch" ./remote-agent-dispatch.py {
    tools = [ pkgs.bash ];
    env = {
      DISPATCH_UNDER_TEST = ../remote-agent-dispatch.py;
      QUOTA_UNDER_TEST = ../agent-quota.py;
    };
  };
}
