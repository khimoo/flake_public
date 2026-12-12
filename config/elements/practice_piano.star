# 利用目的（趣味）: ピアノを練習する。
requires = ["brave"]

def writes(gui_apps):
    return [
        write(gui_apps, pkg = inputPkg("piano-rhythm", "default")),
    ]
