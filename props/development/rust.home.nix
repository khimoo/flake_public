# 手段: Rust でプログラムを書く。toolchain はプロジェクトの devShell が持つので、ここでは cargo の設定だけを書く。
# 並列数（slice のないユーザーだけ）は、環境変数（CARGO_BUILD_JOBS）ではなく設定ファイルに書く。Home Manager の環境変数は ~/.profile でしか読まれず、ssh 越しの cargo remote-run には渡らない。
{
  config,
  lib,
  pkgs,
  ...
}:
let
  all = lib.concatLists (builtins.attrValues config.local.rust);
  launchers = map (l: l.rustc_launcher) (builtins.filter (l: !l.last) all);
  last = map (l: l.rustc_launcher) (builtins.filter (l: l.last) all);
  ordered = launchers ++ last;
  wrapper =
    if builtins.length ordered > 1 then
      pkgs.writeShellScript "cargo-rustc-wrapper" "exec${
        lib.concatMapStrings (launcher: " \"${launcher}\"") ordered
      } \"$@\"\n"
    else if ordered != [ ] then
      builtins.head ordered
    else
      null;
in
{
  # rustc を包むラッパー（RUSTC_WRAPPER）。キーは足す機能の名前で、その名前の順に外側から包む。
  # last = true のもの（sccache）が最も内側で rustc を呼ぶ。
  options.local.rust = lib.mkOption {
    default = { };
    type = lib.types.attrsOf (
      lib.types.listOf (
        lib.types.submodule {
          options = {
            rustc_launcher = lib.mkOption { type = lib.types.path; };
            last = lib.mkOption {
              type = lib.types.bool;
              default = false;
            };
          };
        }
      )
    );
  };
  config = {
    assertions = [
      {
        assertion = builtins.length last <= 1;
        message = "rust: only one rustc launcher can be last";
      }
    ];
    home.file.".cargo/config.toml".text =
      "[build]\n" + (if wrapper != null then "rustc-wrapper = \"${wrapper}\"\n" else "jobs = 8\n");
  };
}
