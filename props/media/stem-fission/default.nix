# 曲を vocals、drums、bass、other に分ける Stem Fission v1-Large を、mimikopi-env の中で動かすコマンド。
# torch は uv がデータディレクトリに入れる。設計判断: docs/architecture/mimikopi-env.md
{
  lib,
  writeShellApplication,
  fetchFromGitHub,
  weightsDir,
}:

writeShellApplication {
  name = "stem-fission-core";
  runtimeEnv = {
    # 純粋な Python なので、ビルドせずに PYTHONPATH で読む。
    STEM_FISSION_SOURCE = fetchFromGitHub {
      owner = "facebookresearch";
      repo = "stem-fission";
      rev = "68b464ecb92f6d6b60747e52a46279b77e401db5";
      hash = "sha256-74eFMPLRTEpZ5pN+5QrN6mm1015E1sc0QmUA6JXgIAQ=";
    };
    STEM_FISSION_FILES = lib.fileset.toSource {
      root = ./.;
      fileset = lib.fileset.unions [
        ./pyproject.toml
        ./uv.lock
        ./separate.py
        ./weights.py
      ];
    };
    STEM_FISSION_WEIGHTS = weightsDir;
  };
  text = builtins.readFile ./core.sh;
}
