# 手段: T3 Code のデスクトップアプリを、常駐の t3code.service につなぐ画面として使う。
{
  config,
  lib,
  pkgs,
  ...
}:
let
  state_dir = config.home.homeDirectory + "/.t3/userdata";
  settings = state_dir + "/desktop-settings.json";
  initial_settings = pkgs.writeText "t3code-desktop-settings.json" (
    builtins.toJSON { localEnvironmentEnabled = false; }
  );
in
{
  local.gui_apps.t3code_desktop = [
    {
      pkg = pkgs.t3code-desktop;
      gpu = "compositor";
      bin = "t3code-desktop";
      desktop = "t3code.desktop";
      mime = [ "x-scheme-handler/t3code" ];
      wayland = true;
    }
  ];
  # 既定ではアプリも ~/.t3 でサーバーを立てようとし、t3code.service が使用中なのでエラーを出して終了する。
  # アプリが窓の位置などを同じファイルに書くので、リンクにせず、無いときだけ置く。
  home.activation.t3codeDesktopSettings = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    if [ ! -e "${settings}" ]; then
      run mkdir -p -m 700 "${state_dir}"
      run install -m 600 ${initial_settings} "${settings}"
    fi
  '';
}
