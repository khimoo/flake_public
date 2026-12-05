# 利用目的（趣味）: プログラムを書く。
requires = ["web_browsing", "shell", "git", "daily_editing", "dev_tools", "use_ai_agents", "build_slice", "sccache"]

def writes(gui_apps):
    return [write(gui_apps, pkg = pkg("typst"))]
