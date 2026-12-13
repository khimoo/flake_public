# 利用目的: ng で Neovim の GUI 編集を行う。
# $EDITOR と $VISUAL を ng-edit にして、git や Claude Code（Ctrl+G）などが開くエディタも ng のウィンドウにする。
requires = ["ng"]

def writes(neovim):
    return [write(neovim, {"editor": "ng-edit"})]

def user_config(ng):
    return {"home": {"home.packages": [shellApp(
        "ng-edit",
        [ng.package],
        repoText("modules/home-manager/dev/ng-edit/ng-edit.sh"),
    )]}}
