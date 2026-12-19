# Cargo on the home server, the sccache configuration and the hint for a missing command.
{
  lib,
  pkgs,
  homes,
  all,
  python,
  package,
  ...
}:
let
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
        python ${./cargo-remote-run.py} ${../cargo-remote-run.sh}
        touch "$out"
      '';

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

  # Cargo builds through each deployed sccache configuration: cache hits, build scripts, proc-macros, rustc
  # wrapper flags, and fallbacks when the cache or the server is unusable.
  sccache = all "sccache" (
    lib.unique (map sccacheBuilds (builtins.filter (u: u.systemd.user.services ? sccache) homes))
  );
}
