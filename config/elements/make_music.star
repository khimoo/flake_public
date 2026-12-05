# 利用目的（趣味）: 音楽を作る・耳コピする。
requires = ["music_production", "use_ai_agents", "mimikopi"]

def writes(gui_apps):
    return [
        write(gui_apps, pkg = pkg("transcribe")),
        write(gui_apps, pkg = pkg("vmpk")),
    ]
