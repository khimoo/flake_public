{ pkgs, ... }:
let
  wine = import ../gui/wine-ja.nix { inherit pkgs; };
in
{
  # Nix store のファイルは更新時刻が同じで、同じ長さのパスに変わると Python が古い .pyc を再利用する。
  home.file.".config/protonfixes/localfixes/wine-ja-fonts".source = "${wine.setup}/bin/wine-ja-fonts";
  # protonfixes は localfixes に __init__.py を作るため、ディレクトリは書き込み可能にする。
  home.file.".config/protonfixes/localfixes/default.py".text = ''
    import __main__ as proton
    import sys
    from pathlib import Path
    from protonfixes import fix


    # A local default replaces the bundled default in both stages.
    def upstream(game_id, stage):
        if fix.config.main.enable_global_fixes:
            fix._run_fix(game_id, stage, default=True)


    def early_with_id(game_id):
        upstream(game_id, "early")


    def main_with_id(game_id):
        upstream(game_id, "main")
        # Steam のゲームは数字、umu-launcher で起動するゲームは umu- で始まる ID になる。
        if game_id.isnumeric() or game_id.startswith("umu-"):
            session = proton.g_session
            env = dict(session.env, WINE_JA_LOADER=proton.g_proton.wine_bin)
            setup = Path(__file__).with_name("wine-ja-fonts")
            if session.run_proc([str(setup), "--auto"], env):
                print("wine-ja-fonts: setup failed for " + game_id, file=sys.stderr)
  '';
}
