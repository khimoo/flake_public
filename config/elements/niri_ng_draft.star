# 手段: Niri 上で ng の常駐フローティング下書きウィンドウをホットキーで出し入れする。
# SDL_APP_ID=ng-draft と Neovim の titlestring=ng-draft で通常の ng と区別し、
# フォーカスが外れたときだけ半透明にして背後の資料を見やすくする。
requires = ["niri_config", "ng"]
needs = ["nixos_system"]

_WINDOW_RULES = [
    """window-rule {
    match app-id=r#"^ng-draft$"#
    match app-id=r#"^ng$"# title=r#"^ng-draft$"#
    open-floating true
    default-column-width { fixed 750; }
    default-window-height { fixed 500; }
    default-floating-position x=24 y=24 relative-to="bottom-right"
    opacity 1.0
}""",
    """window-rule {
    match app-id=r#"^ng-draft$"# is-focused=false
    match app-id=r#"^ng$"# title=r#"^ng-draft$"# is-focused=false
    opacity 0.45
}""",
]

def user_config(niri, ng):
    script_file = file("niri-ng-draft.py", repoText("modules/home-manager/gui/niri/ng-draft.py"))
    helper = shellApp(
        "niri-ng-draft",
        [pkg("python3"), niri.package, ng.package],
        concat("exec python3 ", script_file, ' "$@"\n'),
    )
    return {"home": {"home.packages": [helper]}}

def writes(niri_config):
    return [write(
        niri_config,
        binds = ['Mod+N { spawn "niri-ng-draft"; }'],
        window_rules = _WINDOW_RULES,
    )]
