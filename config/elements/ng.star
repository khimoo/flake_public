needs = ["linux"]
requires = ["neovim", "japanese_input"]

_NG_PKG = repoPkg("packages/ng")

def public():
    return {"package": _NG_PKG}

def writes(gui_apps):
    return [write(gui_apps, pkg = _NG_PKG)]

def user_config():
    return {"home": {"home.packages": [pkg("wl-clipboard"), pkg("xclip")]}}
