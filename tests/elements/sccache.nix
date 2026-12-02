{
  lib,
  pkgs,
  system,
  helpers,
  ...
}:
let
  cacheHome = (helpers.purposeHome system "test-sccache").config;
  service = cacheHome.systemd.user.services.sccache;
  server = lib.head service.Service.ExecStart;
  cargoConfig = cacheHome.home.file.".cargo/config.toml".text;
  sccache = lib.getExe' (lib.findFirst (
    p: p.name == "sccache"
  ) (throw "sccache command is missing") cacheHome.home.packages) "sccache";
in
lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
  sccache =
    (lib.lazyDerivation {
      derivation = (
        assert service.Service.Slice == "build.slice";
        assert service.Service.OOMPolicy == "continue";
        assert service.Service.Restart == "on-failure";
        assert service.Service.RuntimeDirectory == "sccache";
        assert service.Service.RuntimeDirectoryMode == "0700";
        assert service.Install.WantedBy == [ "default.target" ];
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
            pub fn number(_: TokenStream) -> TokenStream { "4".parse().unwrap() }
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
          ''
      );
    })
    // {
      elements = [
        "build_slice"
        "rust"
        "sccache"
      ];
    };
}
