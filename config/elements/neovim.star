# Neovim 本体。機能のコンポーネント（nvim_*）が write で寄与する道具とデータを集め、Lua が読む
# features.lua（lua/config/nix.lua）を作る。機能の一覧は寄与したコンポーネントから決まる。
_CONFIG_DIR = "modules/home-manager/dev/neovim/config"

def _merge(data, more):
    # data は {機能: {名前: 値}}。同じ機能の同じ名前を2つのコンポーネントが寄与したら止める。
    out = {k: dict(v) for k, v in data.items()}
    for feature, values in more.items():
        merged = out.get(feature, {})
        for k, v in values.items():
            if k in merged:
                fail("neovim: two writers set data." + feature + "." + k)
            merged[k] = v
        out[feature] = merged
    return out

def writes(dotfiles_mode):
    return [write(
        dotfiles_mode,
        name = "nvim",
        label = "nvim",
        store = repoPath(_CONFIG_DIR),
        checkout_rel = _CONFIG_DIR,
        reload = "none",
        order = 50,
    )]

def user_config(user, dotfiles_mode, incoming):
    features = []
    packages = []
    lua_packages = []
    data = {}
    # $EDITOR と $VISUAL。寄与が無ければ nvim、あれば寄与されたコマンド（gui_editing の ng-edit）。
    editor = "nvim"
    editor_from = None
    for w in incoming:
        if "editor" in w.value:
            if editor_from:
                fail("neovim: two writers set editor: " + editor_from + ", " + w.source)
            editor = w.value["editor"]
            editor_from = w.source
        name = w.value.get("feature")
        if name:
            features.append(name)
            data = _merge(data, {name: {}})
        for p in w.value.get("packages", []):
            if p not in packages:
                packages.append(p)
        for p in w.value.get("lua_packages", []):
            if p not in lua_packages:
                lua_packages.append(p)
        data = _merge(data, w.value.get("data", {}))
    for name in data:
        if name not in features:
            fail("neovim: data for " + name + ", which no element enables")
    return {"home": {
        "programs.neovim.enable": True,
        "programs.neovim.vimAlias": True,
        # defaultEditor は EDITOR と VISUAL を nvim に固定するので使わず、ここで決めた editor を入れる。
        "programs.neovim.defaultEditor": False,
        "home.sessionVariables.EDITOR": editor,
        "home.sessionVariables.VISUAL": editor,
        "programs.neovim.withNodeJs": True,
        # home.stateVersion が 26.05 未満のあいだ、Home Manager は従来の既定（true）を使うので明示する。
        "programs.neovim.withRuby": False,
        "programs.neovim.withPython3": False,
        # ~/.config/nvim は dotfiles-mode 経由の symlink なので、Home Manager の init.lua はその中に置けない。
        "programs.neovim.sideloadInitLua": True,
        "programs.neovim.extraPackages": packages,
        "programs.neovim.extraLuaPackages": luaPackages(lua_packages),
        "programs.neovim.plugins": [pkg("vimPlugins.lazy-nvim")],
        # 既定は Nix store、Dev モード ON 時だけ checkout を指す（docs/howtouse/dotfiles-mode.md）。
        ("xdg", "configFile", "nvim", "source"): outOfStoreLink(user.home + "/" + dotfiles_mode.links_rel + "/nvim"),
        ("xdg", "dataFile", "nvim/nix/features.lua", "text"): concat(
            "return ",
            lua({"features": sorted(features), "data": data}),
        ),
        # 一時 markdown draft を nvim で開く。/tmp は systemd-tmpfiles が 10 日で消す。
        "home.shellAliases.draft": 'nvim "$(mktemp --suffix=.md)"',
    }}
