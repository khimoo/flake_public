# 手段: Epic Games Store のゲームを Heroic Games Launcher で遊ぶ。
{
  config,
  lib,
  pkgs,
  ...
}:
let
  proton = "heroic/tools/proton/GE-Proton";
  prefixes = "${config.home.homeDirectory}/Games/Heroic/Prefixes";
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
        # Heroic 2.22.4 は、設定ファイルにこの2つが無いと既定値を補わず、未定義のまま使う。
        defaultWinePrefixDir = prefixes;
        winePrefix = "${prefixes}/shared";
      };
    }
  );
in
{
  # Heroic はゲームごとの設定に Proton のパスを書くので、更新しても変わらないパスに置く。
  xdg.configFile.${proton}.source = pkgs.proton-ge-bin.steamcompattool;
  # Heroic が同じファイルに設定を書き戻すので、リンクにせず、無いときだけ置く。
  home.activation.heroicSettings = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    if [ ! -e "${settings}" ]; then
      run mkdir -p "$(dirname "${settings}")"
      run install -m 600 ${initialSettings} "${settings}"
    fi
  '';
}
