# TODO: claude-history の flake が nixpkgs 26.11 でビルドできるようになったら削除し、
#       props/agents/claude_history.home.nix を inputPkg に戻す。
# 背景: 26.11 の cargoSetupHook は onig などの C ライブラリを nixpkgs のものにリンクさせる。
#       claude-history は pkg-config と oniguruma を渡していないので、同梱のソースを使わせる。
# 参照: nixpkgs の doc/release-notes/rl-2611.section.md の dontCargoUseSystemLibs
inputs: final: prev: {
  claude-history =
    inputs.claude-history.packages.${prev.stdenv.hostPlatform.system}.default.overrideAttrs
      {
        dontCargoUseSystemLibs = true;
      };
}
