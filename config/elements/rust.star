# 手段: Rust でプログラムを書く。toolchain はプロジェクトの devShell が持つので、ここでは cargo の設定だけを書く。
# 並列数は、環境変数（CARGO_BUILD_JOBS）ではなく設定ファイルに書く。Home Manager の環境変数は ~/.profile でしか読まれず、ssh 越しの cargo remote-run には渡らない。
def accept(build_line):
    return build_line

def user_config(incoming):
    return {"home": {
        ("home", "file", ".cargo/config.toml", "text"): concat("[build]\njobs = 8\n", *[w.value for w in incoming]),
    }}
