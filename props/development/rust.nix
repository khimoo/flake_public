# 手段: Rust でプログラムを書く。toolchain はプロジェクトの devShell が持つので、ここでは cargo の設定だけを書く。
# 並列数（slice のないユーザーだけ）は、環境変数（CARGO_BUILD_JOBS）ではなく設定ファイルに書く。Home Manager の環境変数は ~/.profile でしか読まれず、ssh 越しの cargo remote-run には渡らない。
{ lib, pkgs }:
{
  accept =
    {
      rustc_launcher,
      last ? false,
    }:
    {
      path = rustc_launcher;
      inherit last;
    };
  home =
    { incoming }:
    let
      launchers = map (w: w.value.path) (builtins.filter (w: !w.value.last) incoming);
      last = map (w: w.value.path) (builtins.filter (w: w.value.last) incoming);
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
    if builtins.length last > 1 then
      throw "rust: only one rustc launcher can be last"
    else
      {
        home.file.".cargo/config.toml".text =
          "[build]\n" + (if wrapper != null then "rustc-wrapper = \"${wrapper}\"\n" else "jobs = 8\n");
      };
}
