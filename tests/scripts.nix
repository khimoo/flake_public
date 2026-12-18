# Runtime behaviour of the repository's scripts and packages, and validators of generated files.
# Tests of a script read the script from the repository. Tests that need a built package or a generated
# file read the ones the real hosts deploy, one instance for each real user that selects the feature, so a
# check stays true when a host drops the feature and covers a host that adds it.
{
  lib,
  pkgs,
  inputs,
  fixtures,
  real,
  ...
}:
let
  hosts = lib.mapAttrsToList (_: h: h.config) real;
  homes = lib.concatMap (host: lib.attrValues host.home-manager.users) hosts;
  # The distinct packages that real users and hosts install, by name.
  deployed =
    match:
    lib.unique (
      builtins.filter (p: match (p.name or "")) (
        lib.concatMap (u: u.home.packages) homes ++ lib.concatMap (h: h.environment.systemPackages) hosts
      )
    );
  named = name: deployed (n: n == name);
  # Builds when every derivation of drvs builds.
  all = name: drvs: pkgs.runCommand name { inherit drvs; } ''touch "$out"'';

  # Runs tests/<name>.py with the arguments args (paths are copied to the store) and the environment env.
  # A test that finds its script beside it in the repository lists the script in repo.
  python =
    name:
    {
      tools ? [ ],
      env ? { },
      args ? [ ],
      repo ? [ ],
    }:
    let
      test = ./. + "/${name}.py";
      source = lib.fileset.toSource {
        root = ../.;
        fileset = lib.fileset.unions ([ test ] ++ repo);
      };
    in
    pkgs.runCommand name ({ nativeBuildInputs = [ pkgs.python3 ] ++ tools; } // env) ''
      export HOME="$TMPDIR"
      python ${if repo == [ ] then test else "${source}/tests/${name}.py"} ${
        lib.concatMapStringsSep " " (arg: "${arg}") args
      }
      touch "$out"
    '';
  module = path: ../modules/home-manager + "/${path}";

  # Script texts of a fixture home, with the home directory and the tools replaced by markers that the
  # test fills in, so the test runs them against fake tools.
  mockPaths =
    home: text:
    builtins.unsafeDiscardStringContext (
      builtins.replaceStrings
        [
          home
          (toString pkgs.git)
          (toString pkgs.sops)
        ]
        [ "@test-home@" "@tools@" "@tools@" ]
        text
    );
  agents = (fixtures.mkHome { name = "test-agents"; }).config;
  package =
    user: name:
    lib.findFirst (p: (p.name or "") == name) (throw "${name} is not installed") user.home.packages;
  inherit
    ((fixtures.mkSystem {
      hostname = "test-agents-users";
      modules = [ ../examples/new-host.nix ];
    }).config.home-manager.users
    )
    bob
    carol
    ;

  fakeBlender = pkgs.runCommand "blender-fake" { version = "0"; } ''
    mkdir -p "$out/bin" "$out/share/applications"
    cat > "$out/bin/blender" <<'EOF'
    #!${pkgs.bash}/bin/bash
    record() { cat > "$STUB_DIR/$1.tmp"; mv "$STUB_DIR/$1.tmp" "$STUB_DIR/$1"; }
    printf '%s\0' "$@" | record blender.args
    env -0 | record blender.env
    echo -n $$ | record blender.pid
    case $STUB_BLENDER in
      wait) exec sleep 600 ;;
      stdin) cat >/dev/null ;;
      exit:*) exit "''${STUB_BLENDER#exit:}" ;;
    esac
    EOF
    chmod +x "$out/bin/blender"
    printf '[Desktop Entry]\nName=Blender\nExec=blender %%f\nType=Application\n' \
      > "$out/share/applications/blender.desktop"
  '';
  fakeGamemode = pkgs.writeTextFile {
    name = "gamemode-fake";
    destination = "/bin/gamemoded";
    executable = true;
    text = ''
      #!${pkgs.python3}/bin/python3
      import os, sys, time

      def record(name, text):
          path = os.path.join(os.environ["STUB_DIR"], name)
          with open(path + ".tmp", "w") as f:
              f.write(text)
          os.rename(path + ".tmp", path)

      if os.environ.get("STUB_GAMEMODED") == "fail":
          sys.exit(1)

      record("gamemoded.args", " ".join(sys.argv[1:]))
      record("gamemoded.pid", str(os.getpid()))
      if os.environ.get("STUB_GAMEMODED") == "once":
          sys.exit(0)
      while True:
          time.sleep(60)
    '';
  };
  launcherWithFakes = pkgs.callPackage ../packages/blender-gpu-defaults {
    blender = fakeBlender;
    gamemode = fakeGamemode;
    util-linux = pkgs.writeShellScriptBin "setpriv" ''
      if [[ -p "$STUB_DIR/arm" ]]; then
        echo $$ > "$STUB_DIR/helper.pid"
        read -r -t 10 < "$STUB_DIR/arm" || exit 1
      fi
      exec ${lib.getExe' pkgs.util-linux "setpriv"} "$@"
    '';
  };

  sccacheBuilds =
    user:
    let
      server = lib.head user.systemd.user.services.sccache.Service.ExecStart;
      cargoConfig = user.home.file.".cargo/config.toml".text;
      sccache = lib.getExe' (package user "sccache") "sccache";
    in
    pkgs.runCommandCC "cargo-sccache"
      {
        nativeBuildInputs = [
          pkgs.cargo
          pkgs.rustc
          pkgs.jq
        ];
      }
      ''
        export HOME="$TMPDIR/home"
        export CARGO_HOME="$HOME/.cargo"
        export XDG_RUNTIME_DIR="$TMPDIR/runtime"
        export XDG_CACHE_HOME="$HOME/cache with spaces"
        mkdir -p "$CARGO_HOME"
        mkdir -m 700 -p "$XDG_RUNTIME_DIR/sccache"

        cat ${pkgs.writeText "config.toml" cargoConfig} - > "$CARGO_HOME/config.toml" <<EOF
        [source.crates-io]
        replace-with = "vendored"

        [source.vendored]
        directory = "$TMPDIR/vendor"
        EOF

        vendor_crate() {
          local name=$1
          mkdir -p "$TMPDIR/vendor/$name/src"
          cat > "$TMPDIR/vendor/$name/Cargo.toml" <<EOF
        [package]
        name = "$name"
        version = "1.0.0"
        edition = "2021"
        EOF
          printf '{"files":{},"package":null}\n' > "$TMPDIR/vendor/$name/.cargo-checksum.json"
          cat > "$TMPDIR/vendor/$name/src/lib.rs"
        }

        vendor_crate plain <<'EOF'
        pub fn value() -> u32 { 1 }
        EOF

        vendor_crate generated <<'EOF'
        include!(concat!(env!("OUT_DIR"), "/private.rs"));
        EOF
        cat > "$TMPDIR/vendor/generated/build.rs" <<'EOF'
        fn main() {
            let out = std::env::var_os("OUT_DIR").unwrap();
            std::fs::write(std::path::PathBuf::from(out).join("private.rs"),
                "pub fn value() -> u32 { 2 }").unwrap();
        }
        EOF

        vendor_crate fixture_macro <<'EOF'
        use proc_macro::TokenStream;
        #[proc_macro]
        pub fn number(_: TokenStream) -> TokenStream {
            let path = std::path::PathBuf::from(std::env::var_os("CARGO_MANIFEST_DIR").unwrap());
            std::fs::read_to_string(path.join("number.txt")).unwrap_or("4".into()).parse().unwrap()
        }
        EOF
        cat >> "$TMPDIR/vendor/fixture_macro/Cargo.toml" <<'EOF'
        [lib]
        proc-macro = true
        EOF

        vendor_crate uses_macro <<'EOF'
        pub fn value() -> u32 { fixture_macro::number!() }
        EOF
        cat >> "$TMPDIR/vendor/uses_macro/Cargo.toml" <<'EOF'
        [dependencies]
        fixture_macro = "1"
        EOF

        build_workspace() (
          local workspace="$TMPDIR/workspace $1"
          export out="$TMPDIR/workspace-$1/outputs/out"
          export NIX_LDFLAGS="$NIX_LDFLAGS -rpath $out/lib"
          mkdir -p "$workspace/src" "$out/lib"
          cd "$workspace"
          cat > Cargo.toml <<'EOF'
        [package]
        name = "fixture"
        version = "0.1.0"
        edition = "2021"

        [dependencies]
        plain = "1"
        generated = "1"
        uses_macro = "1"
        EOF
          cat > src/main.rs <<'EOF'
        fn main() {
            println!("{}", plain::value() + generated::value() + uses_macro::value());
        }
        EOF
          cargo build --offline -j 2 || exit
          test "$(target/debug/fixture)" = 7
        )

        ${server} > server.log 2>&1 &
        server_pid=$!
        trap 'kill "$server_pid" 2>/dev/null || true' EXIT
        namespace=$(readlink /proc/self/ns/mnt)
        [[ $namespace =~ ^mnt:\[([0-9]+)\]$ ]]
        socket="$XDG_RUNTIME_DIR/sccache/''${BASH_REMATCH[1]}.sock"
        for attempt in $(seq 100); do
          [[ -S $socket ]] && break
          kill -0 "$server_pid" 2>/dev/null || break
          sleep 0.05
        done
        if [[ ! -S $socket ]]; then
          cat server.log
          echo "the generated sccache service must start a Unix socket" >&2
          exit 1
        fi

        echo "The first workspace compiles and runs"
        CARGO_CACHE_RUSTC_INFO=0 build_workspace first

        echo "An unchanged workspace does not recompile"
        (cd "$TMPDIR/workspace first" && cargo build --offline) 2> second-build.log
        if grep -q Compiling second-build.log; then
          cat second-build.log
          echo "the second build of an unchanged workspace must not compile anything" >&2
          exit 1
        fi

        ${sccache} --zero-stats > /dev/null

        echo "The second workspace compiles and runs using the same registry libraries"
        CARGO_CACHE_RUSTC_INFO=1 build_workspace second
        ${sccache} --show-stats --stats-format json | jq '.stats | {cache_hits, cache_misses}' > stats.json
        cat stats.json
        if ! jq -e '.cache_hits.counts.Rust == 3 and .cache_misses.counts == {}' stats.json > /dev/null; then
          echo "the second workspace must hit for all three registry libraries with zero misses" >&2
          exit 1
        fi

        echo "Cargo still compiles and runs with CARGO_INCREMENTAL=1"
        CARGO_INCREMENTAL=1 build_workspace incremental

        echo "A release build of a workspace crate follows a file its proc-macro reads"
        mkdir -p "$TMPDIR/release/src"
        cat > "$TMPDIR/release/Cargo.toml" <<'EOF'
        [package]
        name = "release_fixture"
        version = "0.1.0"
        edition = "2021"

        [dependencies]
        fixture_macro = "1"
        EOF
        cat > "$TMPDIR/release/build.rs" <<'EOF'
        fn main() { println!("cargo:rerun-if-changed=number.txt"); }
        EOF
        cat > "$TMPDIR/release/src/lib.rs" <<'EOF'
        pub fn value() -> u32 { fixture_macro::number!() }
        EOF
        cat > "$TMPDIR/release/src/main.rs" <<'EOF'
        fn main() { println!("{}", release_fixture::value()); }
        EOF
        for number in 5 6; do
          printf '%s' "$number" > "$TMPDIR/release/number.txt"
          actual=$(cd "$TMPDIR/release" && cargo run --offline --quiet --release)
          if [[ $actual != "$number" ]]; then
            echo "a release build must use the current number.txt ($number), got $actual" >&2
            exit 1
          fi
        done

        echo "Rustc flags that the Nix rustc wrapper adds take effect"
        cat > "$TMPDIR/vendor/plain/src/lib.rs" <<'EOF'
        pub fn value() -> u32 { if cfg!(nix_flag) { 2 } else { 1 } }
        EOF
        build_workspace flags
        (
          cd "$TMPDIR/workspace flags"
          NIX_RUSTFLAGS="--cfg nix_flag" cargo run --offline --quiet --target-dir flagged > flagged.out
          if [[ $(cat flagged.out) != 8 ]]; then
            echo "NIX_RUSTFLAGS must reach the compiled crate, got $(cat flagged.out)" >&2
            exit 1
          fi
        )

        echo "Cargo still compiles and runs with an unusable generated-source cache"
        XDG_CACHE_HOME=/dev/null build_workspace fallback

        echo "Cargo still compiles and runs with the server stopped"
        ${sccache} --stop-server > /dev/null
        wait "$server_pid"
        trap - EXIT
        # The sandbox has no systemd manager to remove RuntimeDirectory.
        rm -f -- "$socket"
        rmdir "$XDG_RUNTIME_DIR/sccache"
        build_workspace offline
        test ! -S "$socket"
        touch "$out"
      '';
in
{
  # The repository's documents: links, anchors and indexes.
  docs = pkgs.runCommand "docs" { nativeBuildInputs = [ pkgs.python3 ]; } ''
    python ${../scripts/check-docs.py} ${../.}
    touch "$out"
  '';

  purposes-cli = pkgs.runCommand "purposes-cli" { nativeBuildInputs = [ pkgs.python3 ]; } ''
    PYTHONDONTWRITEBYTECODE=1 python -m unittest discover -s ${../tools/purposes-cli} -p 'test_*.py'
    touch "$out"
  '';

  # Activation of private clones and secrets: dry runs, failures, retries and leftovers, against fake git and sops.
  # The builds of clone-repos and pull-repos run shellcheck.
  activation = python "activation" {
    tools = [ pkgs.bash ];
    env = {
      cloneScript = mockPaths "/home/test" (package agents "clone-repos").text;
      secretsScript = mockPaths "/home/test" agents.home.activation.secrets.data;
      # bob declares no secrets.
      emptySecretsScript = mockPaths "/home/bob" bob.home.activation.secrets.data;
      passAsFile = [
        "cloneScript"
        "secretsScript"
        "emptySecretsScript"
      ];
      packages = [
        (package agents "clone-repos")
        (package bob "pull-repos")
      ];
    };
  };

  agent-sync = python "agent-sync" {
    tools = [
      pkgs.bash
      pkgs.jq
    ];
    args = [
      (pkgs.writeText "agent-sync.sh" (mockPaths "/home/test" (package agents "agent-sync").text))
    ];
    env.packages = [ (package agents "agent-sync") ];
  };

  # Home Manager may replace a managed agent skill entry only when it is its own link of an earlier or the
  # current generation; anything else stops the switch instead of moving the user's files to .bak.
  home-file-guard =
    pkgs.runCommand "home-file-guard"
      { check = pkgs.writeText "check.sh" carol.home.activation.homeFileGuard.data; }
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
        for link in .claude .local .local/share .local/share/agent-skills $D .codex .codex/skills; do
          destination="$TMPDIR/target$n"
          fails "mkdir -p $destination \$(dirname $link) && ln -s $destination $link"
          test -d "$destination" && test -z "$(ls -A "$destination")"
        done
        touch "$out"
      '';

  aiboard = pkgs.callPackage ../packages/aiboard {
    inherit (inputs.llm-agents.packages.x86_64-linux) hermes-agent;
  };

  # Fits the residents' profiles to agents.json, with a fake hermes.
  aiboard-sync-profiles =
    pkgs.runCommand "aiboard-sync-profiles"
      { nativeBuildInputs = [ (pkgs.python3.withPackages (ps: [ ps.pyyaml ])) ]; }
      ''
        cp ${module "aiboard/sync-profiles.py"} sync-profiles.py
        cp ${module "aiboard/test_sync_profiles.py"} test_sync_profiles.py
        python3 -m unittest test_sync_profiles
        touch "$out"
      '';

  alook-open = python "alook-open" {
    tools = [
      pkgs.bash
      pkgs.coreutils
      pkgs.util-linux
    ];
    args = [ (module "dev/alook-open.sh") ];
    env.packages = named "alook-open";
  };

  # The launcher's Vulkan default, the OpenGL choice, and the GameMode request and release, with a fake blender and gamemoded.
  blender-launcher = python "blender-launcher" { args = [ launcherWithFakes ]; };

  # The HIP device choice of Cycles keeps the render settings, with a fake bpy.
  blender-cycles-gpu = python "blender-cycles-gpu" {
    args = [ ../packages/blender-gpu-defaults/scripts/startup/cycles_hip_gpu.py ];
  };

  # The deployed Blender loads the startup script in a sandbox without a GPU and keeps a CPU scene on the CPU.
  blender-gpu-fallback = all "blender-gpu-fallback" (
    map (
      blender:
      pkgs.runCommand "blender-gpu-fallback" { } ''
        export HOME=$TMPDIR
        ${blender}/bin/blender -b --factory-startup --python-expr '
        import bpy
        scene = bpy.context.scene
        scene.render.engine = "CYCLES"
        scene.cycles.samples = 7
        bpy.ops.wm.save_as_mainfile(filepath="scene.blend")
        '
        ${blender}/bin/blender -b scene.blend --python-expr '
        import sys, bpy
        scene = bpy.context.scene
        assert "cycles_hip_gpu" in sys.modules, "startup script was not loaded"
        assert scene.cycles.device == "CPU", scene.cycles.device
        assert scene.render.engine == "CYCLES", scene.render.engine
        assert scene.cycles.samples == 7, scene.cycles.samples
        assert not scene.render.use_persistent_data
        open("passed", "w").write("ok")
        '
        test -s passed
        touch "$out"
      ''
    ) (deployed (lib.hasPrefix "blender-gpu-defaults-"))
  );

  cargo-remote-run =
    pkgs.runCommandCC "cargo-remote-run"
      {
        nativeBuildInputs = [
          pkgs.python3
          pkgs.cargo
          pkgs.rustc
          pkgs.rsync
        ];
      }
      ''
        python ${./cargo-remote-run.py} ${module "dev/cargo-remote-run.sh"}
        touch "$out"
      '';

  # Cargo builds through each deployed sccache configuration: cache hits, build scripts, proc-macros, rustc
  # wrapper flags, and fallbacks when the cache or the server is unusable.
  sccache = all "sccache" (
    lib.unique (map sccacheBuilds (builtins.filter (u: u.systemd.user.services ? sccache) homes))
  );

  # A non-interactive bash (an agent's shell) adds how to get a missing command and still exits 127, with the
  # real nix-locate and database. The sandbox has no node.
  command-not-found-hint = all "command-not-found-hint" (
    lib.unique (
      map (
        user:
        pkgs.runCommand "command-not-found-hint" { hint = user.home.sessionVariables.BASH_ENV; } ''
          status=0
          BASH_ENV=$hint ${pkgs.bash}/bin/bash -euo pipefail -c 'node --version' 2> err || status=$?
          cat err
          [ "$status" = 127 ]
          grep -q 'nix shell nixpkgs#nodejs' err
          # This pinned small database has exactly one executable candidate for figlet.
          candidates=$(${user.programs.nix-index.package}/bin/nix-locate \
            --minimal --no-group --type x --type s --whole-name --at-root /bin/figlet)
          [ "$candidates" = figlet.out ]
          status=0
          BASH_ENV=$hint ${pkgs.bash}/bin/bash -euo pipefail -c 'figlet --version' 2> err || status=$?
          cat err
          [ "$status" = 127 ]
          grep -q 'nix shell nixpkgs#figlet' err
          touch "$out"
        ''
      ) (builtins.filter (u: u.programs.nix-index.enable && u.home.sessionVariables ? BASH_ENV) homes)
    )
  );

  dotfiles-mode = python "dotfiles-mode" {
    env.DOTFILES_MODE_SCRIPT = module "dev/dotfiles-mode.py";
  };

  # dotfiles-mode restores the store version of an item, so the wrapper's closure must hold every item.
  dotfiles-mode-closure =
    pkgs.runCommand "dotfiles-mode-closure" { nativeBuildInputs = [ pkgs.python3 ]; }
      ''
        python3 - ${
          lib.concatMapStringsSep " " (p: "${p}/bin/dotfiles-mode") (named "dotfiles-mode")
        } <<'PY'
        import json, os, re, sys
        for wrapper in sys.argv[1:]:
            match = re.search(r"DOTFILES_MODE_MANIFEST=['\"]?(/nix/store/[^\s'\"]+)", open(wrapper).read())
            assert match, f"manifest path not found in {wrapper}"
            for item in json.load(open(match.group(1)))["items"]:
                assert os.path.exists(item["store"]), f"{wrapper}: {item['store']} is not in the closure"
        PY
        touch "$out"
      '';

  flake-deploy = python "flake-deploy" {
    tools = [ pkgs.git ];
    repo = [
      ../scripts/ci/flake-deploy.py
      ../scripts/ci/gcs-object.py
    ];
  };

  gemini-decide = python "gemini-decide" {
    env.GEMINI_DECIDE_UNDER_TEST = module "dev/gemini-decide.py";
  };

  gpu-queue =
    pkgs.runCommand "gpu-queue"
      {
        nativeBuildInputs = [
          (pkgs.python3.withPackages (ps: [
            ps.pyyaml
            ps.ruamel-yaml
          ]))
        ];
      }
      ''
        export HOME="$TMPDIR/home"
        mkdir -p "$HOME" packages
        cp -r ${../packages/gpu-queue} packages/gpu-queue
        cp -r ${../packages/plamo-translate} packages/plamo-translate
        python3 -B -m unittest discover -s packages/gpu-queue -v
        python3 -B -m unittest discover -s packages/plamo-translate/tests -v
        touch "$out"
      '';

  hhkb-bt-audio = pkgs.callPackage ../packages/hhkb-bt-audio { };

  # The KDL of every real user with Niri, read by the Niri of the flake input niri (docs/howtouse/niri.md).
  # Evaluation does not find an unknown node, a duplicate section or a bind that Niri cannot parse.
  niri-config = all "niri-config" (
    lib.concatMap (
      host:
      lib.mapAttrsToList (
        _: user:
        let
          generated = pkgs.writeText "generated.kdl" user.xdg.configFile."niri/generated.kdl".text;
          config = pkgs.writeText "config.kdl" (
            builtins.replaceStrings [ ''include "generated.kdl"'' ] [ ''include "${generated}"'' ] (
              builtins.readFile (module "gui/niri/config.kdl")
            )
          );
        in
        pkgs.runCommand "niri-config" { } ''
          ${lib.getExe host.programs.niri.package} validate -c ${config}
          touch "$out"
        ''
      ) (lib.filterAttrs (_: user: user.xdg.configFile ? "niri/generated.kdl") host.home-manager.users)
    ) hosts
  );

  # keyd reads every generated keyboard file. Evaluation does not find a toggle to an absent layer; keyd
  # finds it only after the switch, and then stops remapping the keyboard.
  keyd-config = pkgs.runCommand "keyd-config" { nativeBuildInputs = [ pkgs.keyd ]; } ''
    ${lib.concatMapStrings (text: "keyd check ${pkgs.writeText "keyd.conf" text}\n") (
      lib.unique (
        lib.concatMap (
          host:
          lib.mapAttrsToList (_: file: file.text) (
            lib.filterAttrs (
              name: _: lib.hasPrefix "keyd/" name && lib.hasSuffix ".conf" name
            ) host.environment.etc
          )
        ) hosts
      )
    )}
    touch "$out"
  '';

  # The brightness keys step through low levels without stopping, also when two presses overlap.
  niri-brightness-step = all "niri-brightness-step" (
    map (
      helper:
      pkgs.runCommand "niri-brightness-step" { } ''
        export XDG_RUNTIME_DIR="$PWD/runtime"
        mkdir "$XDG_RUNTIME_DIR"
        brightnessctl() {
          if [[ "$*" == "--class=backlight --machine-readable info" ]]; then
            local value=$current
            if [[ -n "''${test_state:-}" ]]; then
              value=$(<"$test_state")
              # 連打で、書き込み前にもう一方の読み取りが走る時間を作る。
              sleep 0.5
            fi
            printf 'test-backlight,backlight,%s,0%%,%s\n' "$value" "$maximum"
          elif [[ "$*" == "--class=backlight --device=test-backlight --quiet set $5" ]]; then
            if [[ -n "''${test_state:-}" ]]; then
              printf '%s\n' "$5" > "$test_state"
            else
              printf '%s\n' "$5"
            fi
          else
            return 1
          fi
        }
        export -f brightnessctl
        check() {
          local actual
          actual=$(current="$1" maximum="$2" ${helper}/bin/niri-brightness-step "$3")
          if [[ "$actual" != "$4" ]]; then
            printf 'current=%s max=%s direction=%s: expected [%s], got [%s]\n' "$1" "$2" "$3" "$4" "$actual" >&2
            return 1
          fi
        }
        # spin713 と同じ最大値。境界と、スライダーで中間値にした場合を確かめる。
        check 0 1500 up 15
        check 15 1500 up 75
        check 75 1500 up 150
        check 150 1500 up 225
        check 225 1500 down 150
        check 150 1500 down 75
        check 75 1500 down 15
        check 15 1500 down 0
        check 14 1500 up 15
        check 16 1500 down 15
        check 0 1500 down ""
        check 1500 1500 up ""
        # 複数の % が同じ実輝度に丸められても、次の実輝度へ進める。
        check 0 10 up 1
        check 1 10 down 0

        # 上げるキーを連打しても、1% から 5% を経て 10% まで進む。
        export test_state="$PWD/brightness" current=15 maximum=1500
        printf '%s\n' 15 > "$test_state"
        ${helper}/bin/niri-brightness-step up &
        first=$!
        ${helper}/bin/niri-brightness-step up &
        second=$!
        wait "$first"
        wait "$second"
        actual=$(<"$test_state")
        if [[ "$actual" != 150 ]]; then
          printf 'Two overlapping up requests: expected 150, got %s\n' "$actual" >&2
          exit 1
        fi
        touch "$out"
      ''
    ) (named "niri-brightness-step")
  );

  niri-floating-toggle = python "niri-floating-toggle" {
    env.TOGGLE_FLOATING_SCRIPT = module "gui/niri/toggle-floating.py";
  };
  niri-ng-draft = python "niri-ng-draft" { env.NG_DRAFT_SCRIPT = module "gui/niri/ng-draft.py"; };
  niri-rotate = python "niri-rotate" { env.NIRI_ROTATE_SCRIPT = module "gui/niri/rotate.py"; };
  niri-session-restore = python "niri-session-restore" {
    env = {
      NIRI_SESSION_RESTORE_SCRIPT = module "gui/niri/session-restore.py";
      PYTHONWARNINGS = "error::ResourceWarning";
    };
  };
  quickshell-hub = python "quickshell-hub" {
    env.HUB_VAULT_SCRIPT = module "gui/quickshell/hub-vault.py";
  };
  kanshi-switch = python "kanshi-switch" {
    env.KANSHI_SWITCH_SCRIPT = module "gui/kanshi-switch.py";
  };

  gh-oneshot-token = python "gh-oneshot-token" {
    tools = [ pkgs.openssl ];
    repo = [ (module "dev/gh-oneshot-token.py") ];
  };

  minecraft-setup-hooks = python "minecraft-setup-hooks" {
    tools = [ pkgs.gawk ];
    args = [ ../modules/home-manager/minecraft-setup-hooks.sh ];
  };

  ng-remote = python "ng-remote" {
    tools = [
      pkgs.neovim-unwrapped
      pkgs.gawk
    ];
    args = [
      (module "dev/ng-remote/ng-remote.sh")
      (module "dev/ng-remote/ng-remote.lua")
    ];
  };

  quaderno = pkgs.runCommand "quaderno" { nativeBuildInputs = [ pkgs.python3 ]; } ''
    cp ${../modules/home-manager/quaderno_plan.py} quaderno_plan.py
    cp ${../modules/home-manager/quaderno_archive.py} quaderno_archive.py
    cp ${../modules/home-manager/quaderno_transfer.py} quaderno_transfer.py
    cp ${./quaderno-plan.py} test_quaderno_plan.py
    cp ${./quaderno-archive.py} test_quaderno_archive.py
    cp ${./quaderno-transfer.py} test_quaderno_transfer.py
    python test_quaderno_plan.py
    python test_quaderno_archive.py
    python test_quaderno_transfer.py
    touch "$out"
  '';

  remote-agent-dispatch = python "remote-agent-dispatch" {
    tools = [ pkgs.bash ];
    env = {
      DISPATCH_UNDER_TEST = module "dev/remote-agent-dispatch.py";
      QUOTA_UNDER_TEST = module "dev/agent-quota.py";
    };
  };

  # The kitty side of smart-splits, with the local patch of the overlay, a real PTY and Neovim, and a kitty
  # that answers only the layout query.
  smart-splits-kitty =
    let
      kitty = pkgs.writeShellScriptBin "kitty" ''
        test "$*" = '@ ls' || exit 1
        printf '[]\n'
      '';
      overlaid = import inputs.nixpkgs {
        system = "x86_64-linux";
        inherit (fixtures) overlays;
      };
    in
    python "smart-splits-kitty" {
      tools = [
        pkgs.neovim
        kitty
      ];
      args = [ overlaid.vimPlugins.smart-splits-nvim ];
    };

  tailnet-gate = pkgs.callPackage ../packages/tailnet-gate { };

  # The tailnet gate in front of the board: the host's real Caddyfile with only ports and the log directory
  # moved. In the sandbox every connection comes from the machine itself, so --self decides whether the
  # device is on the allow list.
  tailnet-gate-e2e = all "tailnet-gate-e2e" (
    lib.mapAttrsToList
      (
        name: host:
        let
          server = host.config;
          auth = pkgs.callPackage ../packages/tailnet-gate { };
        in
        pkgs.runCommand "tailnet-gate-e2e"
          {
            nativeBuildInputs = [
              pkgs.caddy
              pkgs.curl
              pkgs.python3
            ];
          }
          ''
            export HOME=$TMPDIR XDG_DATA_HOME=$TMPDIR/data XDG_CONFIG_HOME=$TMPDIR/config
            mkdir -p log
            sed -e "s|/var/log/caddy/|$PWD/log/|" \
                -e 's|^http://\([a-z.]*\) {|http://\1:18080 {|' -e 's|:8780|:18780|g' -e 's|8781|18781|' \
                -e 's|127.0.0.1:15280|127.0.0.1:25281|' -e 's|${name}:18780|127.0.0.1:18780|' \
                ${server.services.caddy.configFile} > Caddyfile
            sed -i '1,/^}/c {\n\tadmin off\n}' Caddyfile
            cat > up.py <<'EOF'
            from http.server import BaseHTTPRequestHandler, HTTPServer
            class H(BaseHTTPRequestHandler):
                def do_GET(self):
                    body = ("host=" + self.headers.get("Host", "")).encode()
                    self.send_response(200)
                    self.send_header("Content-Length", str(len(body)))
                    self.end_headers()
                    self.wfile.write(body)
            HTTPServer(("127.0.0.1", 25281), H).serve_forever()
            EOF
            python3 up.py & up=$!
            wait_port() { for _ in $(seq 100); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return; sleep 0.1; done; exit 1; }
            run() {
              ${auth}/bin/tailnet-gate-auth --listen 127.0.0.1:18781 --self "$1" --tailscale /nonexistent & a=$!
              caddy run --config Caddyfile --adapter caddyfile & c=$!
              wait_port 18781; wait_port 18780; wait_port 18080; wait_port 25281
              via_client=$(curl -s -o body -w '%{http_code}' -H 'Host: aiboard.home.arpa' http://127.0.0.1:18080/)
              direct=$(curl -s -o /dev/null -w '%{http_code}' -H 'Host: aiboard.home.arpa' http://127.0.0.1:18780/)
              other=$(curl -s -o /dev/null -w '%{http_code}' -H 'Host: other.example' http://127.0.0.1:18780/)
              kill $a $c; wait $a $c 2>/dev/null || true
            }
            run ${name}
            [ "$via_client $direct $other" = "200 200 403" ] || { echo "allowed: $via_client $direct $other"; exit 1; }
            grep -qx 'host=aiboard.home.arpa' body
            run not-an-allowed-device
            [ "$via_client $direct $other" = "403 403 403" ] || { echo "denied: $via_client $direct $other"; exit 1; }
            kill $up
            touch $out
          ''
      )
      (
        lib.filterAttrs (
          _: host:
          host.config.services.caddy.virtualHosts ? "http://aiboard.home.arpa:8780"
          && host.config.services.caddy.virtualHosts ? "http://aiboard.home.arpa"
        ) real
      )
  );

  windows-vm = python "windows-vm" {
    tools = [ pkgs.util-linux ];
    args = [ ../modules/home-manager/windows-vm.sh ];
    env.packages = named "windows-vm";
  };

  xsaved-scripts =
    pkgs.runCommand "xsaved-scripts"
      {
        nativeBuildInputs = [
          pkgs.rsync
          pkgs.util-linux
        ];
      }
      ''
        bash ${./xsaved-scripts.sh} ${module "xsaved/publish.sh"} ${module "xsaved/xsaved.sh"}
        touch "$out"
      '';
}
