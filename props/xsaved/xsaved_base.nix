# 手段: xsaved を動かすホストに共通の値。ユーザーの xsaved の値を確かめ、データと flake input の
# 場所、xsaved-env に渡す引数を決める。DB を持つサーバー（serve_xsaved）と、取得と計算をするホスト（collect_xsaved）が読む。
# 値だけを持ち、設定は出さない。
# サーバーとほかのホストで同じ場所にするので、ホームからの相対パスでも公開する（ssh の接続先はホームから始まる）。
{ pkgs, inputs }:
let
  _DATA = ".local/share/xsaved";
in
{
  public =
    { user }:
    let
      values = user.xsaved or null;
    in
    if values == null then
      builtins.throw (
        ("xsaved: user " + user.name) + " selects xsaved but has no xsaved attribute set in the host file"
      )
    else
      let
        ml_extra = values.ml_extra or "ml";
      in
      if
        !(builtins.elem ml_extra [
          "ml"
          "ml-cpu"
        ])
      then
        builtins.throw "xsaved: ml_extra must be ml or ml-cpu"
      else
        let
          data = (user.home + "/") + _DATA;
          check_mount = values.check_mount or (values ? data_subvolume);
        in
        {
          data_dir = data;
          data_relative = _DATA;
          project_dir = inputs.xsaved.outPath;
          project_rev = inputs.xsaved.rev;
          # rsync の受け手とバックアップが取る、サーバーの中だけのロック。データディレクトリからの相対パス。
          server_lock = "write.lock";
          # サーバーの表に database がないときの名前。collect_xsaved はサーバーの表から同じ規則で読む。
          default_database = "xsaved";
          check_mount = check_mount;
          # gallery-dl の --cookies-from-browser に渡す値（例 "firefox:/home/pomu/.config/zen/default"）。
          # 既定の "firefox" は ~/.mozilla/firefox の既定のプロファイルを読むので、X にログインしたブラウザが別なら表で指定する。
          cookies_from_browser = values.cookies_from_browser or "firefox";
          values = values;
          ml_extra = ml_extra;
          env_args = {
            dataDir = data;
            hsaOverrideGfxVersion = values.hsa_override or null;
            checkMount = check_mount;
            mlExtra = ml_extra;
          };
          # メジャー版を上げるとデータディレクトリの移行が要るので、stateVersion に連動させない。
          postgresql = pkgs.postgresql_17;
          systemd = pkgs.systemd;
        };
}
