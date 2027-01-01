# 手段: Epic Games Store のゲームを Heroic Games Launcher で遊ぶ。
{
  config,
  lib,
  pkgs,
  ...
}:
let
  proton-ge = import ./proton-ge.nix { inherit pkgs; };
  proton = "heroic/tools/proton/GE-Proton";
  games = "${config.home.homeDirectory}/Games/Heroic";
  # セーブデータが入りうるので、取得し直せるゲーム本体とは分ける。
  prefixes = "${config.xdg.dataHome}/heroic/prefixes";
  settings = "${config.xdg.configHome}/heroic/config.json";
  initialSettings = pkgs.writeText "heroic-config.json" (
    builtins.toJSON {
      version = "v0";
      defaultSettings = {
        # ゲームの間、ほかの GPU の処理を待たせる（gamemode.home.nix）。
        useGameMode = true;
        # 無いと、Heroic は PATH にある wine を既定に選ぶ。
        wineVersion = {
          type = "proton";
          name = baseNameOf proton;
          bin = "${config.xdg.configHome}/${proton}/proton";
        };
        defaultInstallPath = games;
        # Heroic 2.22.4 は、設定ファイルにこの2つが無いと既定値を補わず、未定義のまま使う。
        defaultWinePrefixDir = prefixes;
        winePrefix = "${prefixes}/shared";
      };
    }
  );
in
{
  # Heroic はゲームごとの設定に Proton のパスを書くので、更新しても変わらないパスに置く。
  xdg.configFile.${proton}.source = proton-ge.steamcompattool;
  # Heroic が同じファイルに設定を書き戻すので、リンクにせず、無いときだけ置く。
  home.activation.heroicSettings = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    # 無いと、Heroic はインストール先を書き込めない場所として警告する。
    run mkdir -p "${games}"
    if [ ! -e "${settings}" ]; then
      run mkdir -p "$(dirname "${settings}")"
      run install -m 600 ${initialSettings} "${settings}"
    fi
  '';
}
