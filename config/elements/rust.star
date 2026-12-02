# 手段: Rust でプログラムを書く。toolchain はプロジェクトの devShell が持つので、ここでは cargo の設定だけを書く。
# 並列数（slice のないユーザーだけ）は、環境変数（CARGO_BUILD_JOBS）ではなく設定ファイルに書く。Home Manager の環境変数は ~/.profile でしか読まれず、ssh 越しの cargo remote-run には渡らない。
def accept(rustc_launcher, last = False):
    return struct(path = rustc_launcher, last = last)

def user_config(incoming):
    launchers = [w.value.path for w in incoming if not w.value.last]
    last = [w.value.path for w in incoming if w.value.last]
    if len(last) > 1:
        fail("rust: only one rustc launcher can be last")
    launchers += last

    if len(launchers) > 1:
        wrapper = script("cargo-rustc-wrapper", concat(
            "exec", *[concat(' "', launcher, '"') for launcher in launchers] + [' "$@"\n']
        ))
    elif launchers:
        wrapper = launchers[0]
    else:
        wrapper = None

    build_line = concat('rustc-wrapper = "', wrapper, '"\n') if wrapper else "jobs = 8\n"
    return {"home": {
        ("home", "file", ".cargo/config.toml", "text"): concat("[build]\n", build_line),
    }}
