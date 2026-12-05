# 利用目的（仕事）: AI を使わずにプログラムを書く（AI を使えない会社のホストで選ぶ）。AI を使える職場になったら、このコンポーネントを消して programming を選ぶ。
requires = ["web_browsing", "shell", "git", "daily_editing", "dev_tools", "use_uv"]

def writes(gui_apps):
    return [write(gui_apps, pkg = pkg("typst"))]
