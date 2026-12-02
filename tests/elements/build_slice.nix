{
  lib,
  pkgs,
  system,
  helpers,
  ...
}:
let
  sliceHome = (helpers.purposeHome system "test-build-slice").config;
  slice = sliceHome.systemd.user.slices.build.Slice;
  cargoConfig = sliceHome.home.file.".cargo/config.toml".text;
  baselineConfig = helpers.home.config.home.file.".cargo/config.toml".text;
  buildConfig = (builtins.fromTOML (builtins.unsafeDiscardStringContext cargoConfig)).build;
in
lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
  cargo-build-slice =
    (lib.lazyDerivation {
      derivation = (
        assert slice.CPUWeight == 10;
        assert slice.MemoryHigh == "70%";
        assert baselineConfig == "[build]\njobs = 8\n";
        # slice に入るユーザーは並列数を絞らない（slice のないユーザーだけ 8）。
        assert !(buildConfig ? jobs);
        assert buildConfig ? rustc-wrapper;
        assert sliceHome.home.sessionVariables.CARGO_CACHE_RUSTC_INFO == "0";
        pkgs.runCommandCC "cargo-build-slice"
          {
            nativeBuildInputs = [
              pkgs.cargo
              pkgs.rustc
            ];
            inherit (sliceHome.home.sessionVariables) CARGO_CACHE_RUSTC_INFO;
          }
          ''
            export HOME="$TMPDIR/home"
            export CARGO_HOME="$HOME/.cargo"
            export XDG_RUNTIME_DIR="$TMPDIR/runtime"
            mkdir -p "$CARGO_HOME" src
            cp ${pkgs.writeText "config.toml" cargoConfig} "$CARGO_HOME/config.toml"

            cat > Cargo.toml <<'EOF'
            [package]
            name = "slice-check"
            version = "0.1.0"
            edition = "2021"
            EOF

            cat > src/main.rs <<'EOF'
            fn main() {
                let mut input = String::new();
                std::io::stdin().read_line(&mut input).unwrap();
                print!("received: {input}");
                std::process::exit(7);
            }
            EOF

            printf 'cargo input\n' > input
            printf 'received: cargo input\n' > expected
            status=0
            cargo run --offline --quiet < input > actual || status=$?
            test "$status" -eq 7
            cmp expected actual
            touch "$out"
          ''
      );
    })
    // {
      elements = [
        "build_slice"
        "rust"
      ];
    };
}
