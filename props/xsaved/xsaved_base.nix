# 手段: xsaved を動かすホストに共通の値。DSL の事実で渡された xsaved の値を確かめ、データと flake input の
# 場所、xsaved-env に渡す引数を決める。DB を持つサーバー（serve_xsaved）と、取得と計算をするホスト（collect_xsaved）が読む。
# 値だけを持ち、設定は出さない。
# サーバーとほかのホストで同じ場所にするので、ホームからの相対パスでも公開する（ssh の接続先はホームから始まる）。
{
  inputs,
  pkgs,
  home,
  database ? null,
  web_port ? null,
  ml_extra ? "ml",
  cookies_from_browser ? "firefox",
  hsa_override ? null,
  data_subvolume ? null,
  check_mount ? null,
  backup_repository ? null,
}:
let
  _DATA = ".local/share/xsaved";
  resolvedDatabase = if database == null then "xsaved" else database;
  resolvedPort = if web_port == null then 8765 else web_port;
  resolvedCheckMount = if check_mount != null then check_mount else data_subvolume != null;
in
if !(builtins.elem ml_extra [ "ml" "ml-cpu" ]) then
  builtins.throw "xsaved: ml_extra must be ml or ml-cpu"
else
  let
    data = "${home}/${_DATA}";
  in
  {
    data_dir = data;
    data_relative = _DATA;
    project_dir = inputs.xsaved.outPath;
    project_rev = inputs.xsaved.rev;
    # rsync の受け手とバックアップが取る、サーバーの中だけのロック。データディレクトリからの相対パス。
    server_lock = "write.lock";
    # gallery-dl の --cookies-from-browser に渡す値（例 "firefox:/home/pomu/.config/zen/default"）。
    # 既定の "firefox" は ~/.mozilla/firefox の既定のプロファイルを読むので、X にログインしたブラウザが別なら事実で指定する。
    inherit
      resolvedDatabase
      resolvedPort
      ml_extra
      cookies_from_browser
      hsa_override
      data_subvolume
      backup_repository
      ;
    database = resolvedDatabase;
    web_port = resolvedPort;
    check_mount = resolvedCheckMount;
    env_args = {
      dataDir = data;
      hsaOverrideGfxVersion = hsa_override;
      checkMount = resolvedCheckMount;
      mlExtra = ml_extra;
    };
    # メジャー版を上げるとデータディレクトリの移行が要るので、stateVersion に連動させない。
    postgresql = pkgs.postgresql_17;
    systemd = pkgs.systemd;
  }
