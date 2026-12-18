# 手段: Niri 上で ng の常駐フローティング下書きウィンドウをホットキーで出し入れする。
# SDL_APP_ID=ng-draft と Neovim の titlestring=ng-draft で通常の ng と区別し、
# フォーカスが外れたときだけ半透明にして背後の資料を見やすくする。
{ pkgs }:
let
  _WINDOW_RULES = [
    ''
      window-rule {
          match app-id=r#"^ng-draft$"#
          match app-id=r#"^ng$"# title=r#"^ng-draft$"#
          open-floating true
          default-column-width { fixed 750; }
          default-window-height { fixed 500; }
          default-floating-position x=24 y=24 relative-to="bottom-right"
          opacity 1.0
      }''
    ''
      window-rule {
          match app-id=r#"^ng-draft$"# is-focused=false
          match app-id=r#"^ng$"# title=r#"^ng-draft$"# is-focused=false
          opacity 0.45
      }''
  ];
in
{
  needs = [ "nixos_system" ];
  home =
    { niri, ng }:
    let
      script_file = pkgs.writeText "niri-ng-draft.py" (
        builtins.readFile ../../../modules/home-manager/gui/niri/ng-draft.py
      );
      helper = pkgs.writeShellApplication {
        name = "niri-ng-draft";
        runtimeInputs = [
          pkgs.python3
          niri.package
          ng.package
        ];
        text = ("exec python3 ${script_file} \"$@\"\n");
      };
    in
    {
      home.packages = [ helper ];
    };
  writes =
    { niri_config }:
    [
      {
        target = "niri_config";
        kwargs = {
          binds = [ "Mod+N { spawn \"niri-ng-draft\"; }" ];
          window_rules = _WINDOW_RULES;
        };
      }
    ];
}
