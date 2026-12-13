requires = ["kitty"]

_DEFAULT_FONTS = {
    "sansSerif": ["IBM Plex Sans JP", "Noto Sans CJK JP"],
    "serif": ["IBM Plex Serif", "Noto Serif CJK JP"],
    "monospace": ["PlemolJP Console NF", "IBM Plex Mono", "Noto Sans Mono CJK JP"],
    "emoji": ["Noto Color Emoji"],
}

# Fontconfig 付属の 40-nonlatin.conf / 45-latin.conf に未登録のため 49-sansserif.conf で sans-serif に落ちてしまう明朝・等幅名。
# 本物が入っていない環境でのみ既定の serif / monospace へ逃がす（accept）。
_SERIF_FALLBACK_FAMILIES = [
    "Yu Mincho",
    "YuMincho",
    "游明朝",
    "游明朝体",
    "Hiragino Mincho ProN",
    "Hiragino Mincho Pro",
    "ヒラギノ明朝 ProN",
    "ヒラギノ明朝 Pro",
    "MS Mincho",
    "MS PMincho",
    "ＭＳ Ｐ明朝",
    "BIZ UDMincho",
    "BIZ UDPMincho",
]

_MONOSPACE_FALLBACK_FAMILIES = [
    "Menlo",
    "Monaco",
    "Cascadia Code",
    "Lucida Console",
    "Fira Code",
    "Source Code Pro",
]

def _font_aliases():
    # Fontconfig 付属の 65-nonlatin.conf の system-ui 候補には Linux に実在する CJK として Noto Sans CJK KR しか無い。
    # Segoe UI や Yu Gothic UI 経由だと system-ui が weak になり 48-guessfamily.conf の genericfamily スコアに負けるため、binding = "strong" で上書きする。
    aliases = {
        "system-ui": {"binding": "strong", "prefer": _DEFAULT_FONTS["sansSerif"]},
    }
    for family in _SERIF_FALLBACK_FAMILIES:
        aliases[family] = {"binding": "same", "accept": _DEFAULT_FONTS["serif"]}
    for family in _MONOSPACE_FALLBACK_FAMILIES:
        aliases[family] = {"binding": "same", "accept": _DEFAULT_FONTS["monospace"]}
    return aliases

def _hm_font_aliases(aliases):
    entries = []
    for family, rule in aliases.items():
        entry = {"@binding": rule["binding"], "family": family}
        if "prefer" in rule:
            entry["prefer"] = {"family": rule["prefer"]}
        if "accept" in rule:
            entry["accept"] = {"family": rule["accept"]}
        entries.append(entry)
    return entries

_FONT_ALIASES = _font_aliases()

def _font_packages():
    return [
        pkg("ibm-plex"),
        pkg("plemoljp-nf"),
        pkg("ipafont"),
        pkg("ipaexfont"),
        pkg("noto-fonts"),
        pkg("noto-fonts-cjk-sans"),
        pkg("noto-fonts-cjk-serif"),
        pkg("noto-fonts-color-emoji"),
    ]

def public():
    return {
        "terminal_font": {"package": pkg("plemoljp-nf"), "name": "PlemolJP Console NF"},
        "font_packages": _font_packages(),
        "default_fonts": _DEFAULT_FONTS,
        "font_aliases": _FONT_ALIASES,
    }

def user_config():
    return {"home": {
        "home.packages": _font_packages(),
        "fonts.fontconfig.enable": True,
        "fonts.fontconfig.defaultFonts": _DEFAULT_FONTS,
        "fonts.fontconfig.configFile.aliases": {
            "enable": True,
            "priority": 53,
            "settings": {
                "description": "Set system-ui and missing serif/monospace font aliases",
                "alias": _hm_font_aliases(_FONT_ALIASES),
            },
        },
        # kitty の背景透過と、nvim の背景透過の autocmd を連携させる（modules/home-manager/dev/neovim/config/）。
        "home.sessionVariables.TERMINAL_TRANSPARENT": "1",
    }}
