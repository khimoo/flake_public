# 手段: Rust でプログラムを書く。toolchain はプロジェクトの devShell が持つので、ここでは cargo の設定だけを書く。
# 並列数（slice のないユーザーだけ）は、環境変数（CARGO_BUILD_JOBS）ではなく設定ファイルに書く。Home Manager の環境変数は ~/.profile でしか読まれず、ssh 越しの cargo remote-run には渡らない。
def accept(build_line):
    return build_line

def user_config(incoming):
    # build_slice が rustc-wrapper を書くユーザーは、ビルドを低優先度の slice に入れて CPU とメモリを抑えるので、並列数を絞らない。
    # slice のないユーザー（例: WSL）だけ、メモリを使い切らないよう 8 に絞る。
    jobs = "" if incoming else "jobs = 8\n"
    return {"home": {
        ("home", "file", ".cargo/config.toml", "text"): concat("[build]\n", jobs, *[w.value for w in incoming]),
    }}
