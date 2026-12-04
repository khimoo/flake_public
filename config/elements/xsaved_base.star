# 手段: xsaved を動かすホストに共通の値。ユーザーの表（[[users]] の直後の [users.xsaved]）を確かめ、データと本番用の checkout の
# 場所、xsaved-env に渡す引数を決める。DB を持つサーバー（serve_xsaved）と、取得と計算をするホスト（collect_xsaved）が読む。
# 値だけを持ち、設定は出さない。

# サーバーとほかのホストで同じ場所にするので、ホームからの相対パスでも公開する（ssh の接続先はホームから始まる）。
_DATA = ".local/share/xsaved"
_PROJECT = ".local/share/xsaved-app"

def public(user):
    values = getattr(user, "xsaved", None)
    if values == None:
        fail("xsaved: user " + user.name + " selects xsaved but has no [users.xsaved] table in the host file")
    ml_extra = values.get("ml_extra", "ml")
    if ml_extra not in ["ml", "ml-cpu"]:
        fail("xsaved: ml_extra must be ml or ml-cpu")
    data = user.home + "/" + _DATA
    check_mount = values.get("check_mount", "data_subvolume" in values)
    return {
        "data_dir": data,
        "data_relative": _DATA,
        "project_dir": user.home + "/" + _PROJECT,
        "project_relative": _PROJECT,
        # rsync の受け手とバックアップが取る、サーバーの中だけのロック。データディレクトリからの相対パス。
        "server_lock": "write.lock",
        # サーバーの表に database がないときの名前。collect_xsaved はサーバーの表から同じ規則で読む。
        "default_database": "xsaved",
        "check_mount": check_mount,
        # gallery-dl の --cookies-from-browser に渡す値（例 "firefox:/home/pomu/.config/zen/default"）。
        # 既定の "firefox" は ~/.mozilla/firefox の既定のプロファイルを読むので、X にログインしたブラウザが別なら表で指定する。
        "cookies_from_browser": values.get("cookies_from_browser", "firefox"),
        "values": values,
        "ml_extra": ml_extra,
        "env_args": {
            "dataDir": data,
            "hsaOverrideGfxVersion": values.get("hsa_override", None),
            "checkMount": check_mount,
            "mlExtra": ml_extra,
        },
        # メジャー版を上げるとデータディレクトリの移行が要るので、stateVersion に連動させない。
        "postgresql": pkg("postgresql_17"),
        "systemd": pkg("systemd"),
    }
