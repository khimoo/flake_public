# 目的: 自分用サーバとして、GUI アプリを waypipe で手元の画面に出せるようにする（docs/howtouse/tailscale.md）。
requires = ["expose_services"]
needs = ["linux"]
role = True

def user_config():
    return {"home": {"home.packages": [pkg("waypipe"), pkg("xwayland-satellite")]}}
