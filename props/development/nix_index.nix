# comma と nix-index の command-not-found の handler は、bin/ だけを索引した小さいデータベースを
# 共有する。理由: docs/howtouse/cli-tools/comma.md
{
  lib,
  pkgs,
  inputs,
}:
let
  _DB = inputs.nix-index-database.packages.${pkgs.stdenv.hostPlatform.system}.nix-index-with-small-db;
in
{
  # 上流のモジュールは全体のデータベース（約 100 MiB）を ~/.cache/nix-index に置く。
  # 2つのラッパーはどちらも NIX_INDEX_DATABASE を設定し、そこを読まない。
  home =
    { }:
    let
      locate = "${_DB}/bin/nix-locate";
      # PATH に無いコマンドを handler の中で呼ぶと handler が再帰するので、道具は絶対パスで呼ぶ。
      sed = lib.getExe' pkgs.gnused "sed";
      grep = lib.getExe' pkgs.gnugrep "grep";
      paste = lib.getExe' pkgs.coreutils "paste";
      # 対話シェルは nix-index の handler を使う。エージェントが実行する非対話の bash は .bashrc を
      # 読まないので、BASH_ENV から同じ種類の案内を定義する。取得や実行はせず、終了コードは 127 のまま。
      hint = pkgs.writeText "command-not-found-hint.bash" (
        lib.concatStrings [
          ''
            command_not_found_handle() {
              local cmd=$1 found best candidates
              printf '%s: command not found\n' "$cmd" >&2
              # nix-locate の出力を head へ直接つなぐと、閉じたパイプへの書き込みで nix-locate が落ちる。
              found=$(''
          locate
          " --minimal --no-group --type x --type s --whole-name --at-root \"/bin/$cmd\" 2>/dev/null \\\n    | "
          sed
          " -e 's/\\.out$//' -e '/^tests\\./d' || true)\n  {\n    echo \"この環境は NixOS で、多くのコマンドはシステム全体には入っていない。\"\n    echo \"プロジェクトに flake.nix や .envrc があれば、その devShell の中で実行する（nix develop / direnv）。\"\n    if [ -n \"$found\" ]; then\n      best=$(printf '%s\\n' \"$found\" | "
          grep
          " -x -m1 -F -- \"$cmd\" || printf '%s\\n' \"$found\" | "
          sed
          " -n 1p || true)\n      candidates=$( { printf '%s\\n' \"$best\"; printf '%s\\n' \"$found\" | "
          grep
          " -v -x -F -- \"$best\"; } | "
          sed
          " -n 1,3p | "
          paste
          ''
             -sd ' ' || true)
                  echo "単発で使うなら: nix shell nixpkgs#$best -c $cmd ...（候補: $candidates）"
                fi
                case $cmd in
                  pip | pip3) echo "Nix の Python には pip install できない。uv か devShell を使う。" ;;
                esac
              } >&2
              return 127
            }
          ''
        ]
      );
    in
    {
      imports = [ inputs.nix-index-database.homeModules.nix-index ];
      programs.nix-index.package = _DB;
      home.sessionVariables.BASH_ENV = "${hint}";
    };
}
