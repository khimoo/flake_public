# 手段: ONLYOFFICE Desktop Editors で Office 文書を閲覧・編集する。
needs = ["x86_64_linux"]

def writes(gui_apps):
    return [write(
        gui_apps,
        pkg = pkg("onlyoffice-desktopeditors"),
        desktop = "onlyoffice-desktopeditors.desktop",
        mime = [
            "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
            "application/vnd.ms-excel",
            "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
            "application/msword",
            "application/vnd.openxmlformats-officedocument.presentationml.presentation",
            "application/vnd.ms-powerpoint",
        ],
    )]
